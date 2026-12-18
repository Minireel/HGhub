import { computed, Scroll, signal, Text, View } from "nsh";
import { CloudShelf } from "./CloudShelf";
import { call } from "../state/requests";
import { hpp } from "../bridge";
import {
  favorites, clearHistory, lookup, tracking, library, refreshLibrary, reportError, sources,
  history,
  openTab,
  playDramaFrom,
  plugins,
  showToast,
} from "../state/store";
import { palette } from "../theme/tokens";
import { CinemaButton, HGhubLogo, PillTab } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { PosterCard } from "../ui/PosterCard";

type MineSubTab = "history" | "favorites" | "tracking" | "cloud";

function chunkRows<T>(items: T[], cols: number): T[][] {
  const rows: T[][] = [];
  for (let i = 0; i < items.length; i += cols) {
    rows.push(items.slice(i, i + cols));
  }
  return rows;
}

export function MinePage() {
  const subTab = signal<MineSubTab>("history");
  const confirm=signal(false);
  const editing=signal(false), chosen=signal<string[]>([]);
  function editHistory(value:boolean) {
    editing.set(value); chosen.set([]); confirm.set(false);
  }
  function select(id:string) {
    confirm.set(false);
    chosen.update(ids=>ids.includes(id)?ids.filter(x=>x!==id):[...ids,id]);
  }
  function switchTab(tab:MineSubTab) {editHistory(false);subTab.set(tab);}
  async function checkTracking(){
    let count=0;
    try {
      for(const p of sources().filter(p=>p.raw.methods.includes("updates.check"))) {
        const rows=library().filter(e=>e.tracking&&e.pluginId===p.id);
        for(let i=0;i<rows.length;i+=30){
          const items=rows.slice(i,i+30).map(e=>({mediaId:e.mediaId,episodeCount:e.item.episodeCount,updatedAt:e.item.updatedAt}));
          const updates=await call<{mediaId:string;latestLabel?:string;episodeCount?:number;updatedAt?:number}[]>(p.id,"updates.check",{items});
          for(const u of updates){
            const row=rows.find(x=>x.mediaId===u.mediaId);if(!row)continue;
            const item={...row.item,episodeCount:u.episodeCount??row.item.episodeCount,updatedAt:u.updatedAt??row.item.updatedAt};
            await hpp("library.put",{pluginId:p.id,item,latestLabel:u.latestLabel});count++;
          }
        }
      }
      await refreshLibrary();showToast(count?"已刷新 "+count+" 条追更信息":"未找到新的更新，部分片源可能未提供追更接口");
    } catch(e){reportError(e);}
  }

  const historyItems = computed(() =>
    history()
      .map((entry) => {
        const drama = lookup(entry.dramaId);
        return drama ? { entry, drama } : null;
      })
      .filter((x): x is NonNullable<typeof x> => x !== null),
  );

  const favoriteDramas = computed(() =>
    (subTab()==="tracking"?tracking():favorites())
      .map((id) => lookup(id))
      .filter((x): x is NonNullable<typeof x> => x !== undefined),
  );

  const activePluginCount = computed(() => plugins().filter((p) => p.enabled).length);

  return (
    <Scroll
      style={{ flex: 1, backgroundColor: palette().bgVoid }}
      contentStyle={{ paddingHorizontal: 24, paddingTop: 10, paddingBottom: 24, gap: 18 }}
    >
      {/* Desktop Local Library Profile Card */}
      <View
        style={{
          padding: 22,
          borderRadius: 26,
          borderCurve: "continuous",
          backgroundColor: palette().bgSurface,
          boxShadow: palette().shadowCard,
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          gap: 20,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", gap: 16 }}>
          <View
            style={{
              width: 60,
              height: 60,
              borderRadius: 20,
              borderCurve: "continuous",
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: palette().bgElevated,
            }}
          >
            <HGhubLogo size={32} compact />
          </View>
          <View style={{ gap: 5 }}>
            <View style={{ flexDirection: "row", alignItems: "center", gap: 10 }}>
              <Text style={{ fontSize: 20, fontWeight: "700", color: palette().inkStrong }}>
                本地片库
              </Text>
              <View
                style={{
                  paddingHorizontal: 9,
                  paddingVertical: 2.5,
                  borderRadius: 999,
                  backgroundColor: palette().bgChip,
                }}
              >
                <Text style={{ fontSize: 11, fontWeight: "500", color: palette().inkSecondary }}>
                  Desktop Local-First
                </Text>
              </View>
            </View>
            <Text style={{ fontSize: 12, color: palette().inkSecondary }}>
              收藏与观看进度保存在本机。云片库由已登录的片源提供。
            </Text>
          </View>
        </View>

        {/* Stats Trio */}
        <View style={{ flexDirection: "row", gap: 10 }}>
          <StatCard label="在看剧集" value={`${historyItems().length}`} />
          <StatCard label="追剧清单" value={String(favorites().length)} />
          <StatCard label="启用插件" value={`${activePluginCount()}`} />
        </View>
      </View>

      {/* Tabs + Clear Action */}
      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
        <View
          style={{
            flexDirection: "row",
            gap: 4,
            padding: 4,
            borderRadius: 999,
            backgroundColor: palette().bgSurface,
          }}
        >
          <PillTab
            label="继续观看"
            icon="clock"
            count={historyItems().length}
            active={subTab() === "history"}
            onPress={() => switchTab("history")}
          />
          <PillTab
            label="我的收藏"
            icon="star"
            count={favorites().length}
            active={subTab() === "favorites"}
            onPress={() => switchTab("favorites")}
          />
          <PillTab label="追更" count={tracking().length} active={subTab()==="tracking"} onPress={()=>switchTab("tracking")}/>
          <PillTab label="云片库" icon="globe" active={subTab()==="cloud"} onPress={()=>switchTab("cloud")}/>
        </View>

        <View style={{ flexDirection: "row", gap: 8 }}>
          <If when={subTab() === "history" && historyItems().length > 0}>
            <CinemaButton label={editing()?"取消":"批量选择"} size="sm" onPress={()=>editHistory(!editing())}/>
            <If when={editing()}><CinemaButton label={chosen().length===historyItems().length?"取消全选":"全选"} size="sm" onPress={()=>{
              confirm.set(false);
              chosen.set(chosen().length===historyItems().length?[]:historyItems().map(x=>x.drama.id));
            }}/></If>
            <CinemaButton
              label={editing()?(confirm()?"确认移除？":"移除所选 ("+chosen().length+")"):(confirm()?"确认清空？":"清空记录")}
              disabled={editing()&&!chosen().length}
              icon="trash"
              size="sm"
              onPress={() => {
                if(!confirm()){confirm.set(true);return;}
                const ids=editing()?chosen():undefined;
                editHistory(false); void clearHistory(ids);
              }}
            />
          </If>
          <CinemaButton
            label="插件管理"
            icon="plugin"
            size="sm"
            onPress={() => openTab("plugins")}
          />
        </View>
      </View>

      <If when={subTab()==="cloud"}><CloudShelf/></If>
      <If when={subTab()==="tracking"}><CinemaButton label="检查剧集更新" size="sm" icon="refresh" onPress={()=>void checkTracking()}/></If>
      {/* Tab 1: Continue Watching */}
      <If when={subTab() === "history"}>
        <If
          when={historyItems().length > 0}
          else={
            <EmptyLibrary
              title="还没有本地观看记录"
              subtitle="去推荐页或分类片库点开一部剧，进度会自动为你保存"
              onAction={() => openTab("recommend")}
            />
          }
        >
          <View style={{ gap: 14 }}>
            <Each of={chunkRows(historyItems(), 5)} key="index">
              {(row) => (
                <View style={{ flexDirection: "row", gap: 14 }}>
                  <Each of={row()} key={(x) => x.drama.id}>
                    {(item) => (
                      <View style={{flex:1,gap:4}}><PosterCard
                        drama={item().drama}
                        progress={item().entry.progress}
                        subtitle={(item().entry.label || (Math.floor(item().entry.position/60)+"分"+Math.floor(item().entry.position%60)+"秒"))+" · "+item().entry.updatedAt}
                        onPlay={() =>
                          editing()?select(item().drama.id):playDramaFrom(item().drama.id)
                        }
                      />
                      <CinemaButton label={editing()?(chosen().includes(item().drama.id)?"已选":"选择"):"移除记录"} size="sm"
                        variant={editing()&&chosen().includes(item().drama.id)?"primary":"ghost"}
                        onPress={()=>editing()?select(item().drama.id):void clearHistory(item().drama.id)}/>
                      </View>
                    )}
                  </Each>
                  <If when={row().length < 5}>
                    <Each of={Array.from({ length: 5 - row().length })} key="index">
                      {() => <View style={{ flex: 1 }} />}
                    </Each>
                  </If>
                </View>
              )}
            </Each>
          </View>
        </If>
      </If>

      {/* Tab 2: Favorites */}
      <If when={subTab() === "favorites"||subTab()==="tracking"}>
        <If
          when={favoriteDramas().length > 0}
          else={
            <EmptyLibrary
              title={subTab()==="tracking"?"还没有追更作品":"追剧清单还是空的"}
              subtitle="在详情中标记追更，或点击海报上的星标加入收藏"
              onAction={() => openTab("category")}
            />
          }
        >
          <View style={{ gap: 14 }}>
            <Each of={chunkRows(favoriteDramas(), 5)} key="index">
              {(row) => (
                <View style={{ flexDirection: "row", gap: 14 }}>
                  <Each of={row()} key={(d) => d.id}>
                    {(drama) => (
                      <PosterCard
                        drama={drama()}
                        onPlay={() =>
                          playDramaFrom(drama().id)
                        }
                      />
                    )}
                  </Each>
                  <If when={row().length < 5}>
                    <Each of={Array.from({ length: 5 - row().length })} key="index">
                      {() => <View style={{ flex: 1 }} />}
                    </Each>
                  </If>
                </View>
              )}
            </Each>
          </View>
        </If>
      </If>
    </Scroll>
  );
}

function StatCard(props: { label: string; value: string; gold?: boolean }) {
  return (
    <View
      style={{
        minWidth: 96,
        paddingHorizontal: 14,
        paddingVertical: 12,
        borderRadius: 16,
        backgroundColor: palette().bgSubtle,
        alignItems: "center",
        gap: 3,
      }}
    >
      <Text
        style={{
          fontSize: 20,
          fontWeight: "700",
          color: props.gold ? palette().accentGold : palette().inkStrong,
        }}
      >
        {props.value}
      </Text>
      <Text style={{ fontSize: 11, color: palette().inkMuted }}>{props.label}</Text>
    </View>
  );
}

function EmptyLibrary(props: { title: string; subtitle: string; onAction: () => void }) {
  return (
    <View
      style={{
        paddingVertical: 58,
        borderRadius: 24,
        backgroundColor: palette().bgSurface,
        borderWidth: 1,
        borderColor: palette().borderSubtle,
        alignItems: "center",
        gap: 10,
      }}
    >
      <Icon name="sparkles" size={26} color={palette().accentGold} />
      <Text style={{ fontSize: 15, fontWeight: "600", color: palette().inkStrong }}>
        {props.title}
      </Text>
      <Text style={{ fontSize: 12, color: palette().inkSecondary }}>{props.subtitle}</Text>
      <View style={{ marginTop: 4 }}>
        <CinemaButton label="去逛逛" variant="primary" size="sm" onPress={props.onAction} />
      </View>
    </View>
  );
}
