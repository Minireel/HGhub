import { computed, Scroll, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import type { Drama, PluginItem } from "../data/model";
import { openTab, playDramaFrom, sources, settings, selectedSource, recommendations, loadHome, homeLoading, homeError } from "../state/store";
import { catalog } from "../state/browse";
import { FilterStrip } from "../ui/FilterStrip";
import { palette } from "../theme/tokens";
import { Chip, PillTab, CinemaButton } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { PosterCard } from "../ui/PosterCard";
import { motionMs } from "../ui/Motion";

type CategoryMode = "plugin" | "aggregate";
type SortMode = "heat" | "rating" | "new";

function chunkRows<T>(items: T[], cols: number): T[][] {
  const rows: T[][] = [];
  for (let i = 0; i < items.length; i += cols) {
    rows.push(items.slice(i, i + cols));
  }
  return rows;
}

export function CategoryPage() {
  const viewMode = signal<CategoryMode>("plugin");
  const sourceTagFilter = signal<string>("全部");
  const selectedPluginId=selectedSource;
  const selectedFormat=signal("全部"), selectedGenre=signal("全部");
  const sortMode = signal<SortMode>("heat");
  const sourcePlugins=sources, enabledSources=sources;
  const tagOptions=computed(()=>["全部",...new Set(sources().flatMap(p=>p.tags))]);
  const formats=computed(()=>["全部",...new Set(recommendations().map(d=>d.format))]);
  const genres=computed(()=>["全部",...Array.from(new Set(recommendations().flatMap(d=>d.tags))).slice(0,30)]);
  const filteredSources = computed(() => {
    const tag = sourceTagFilter();
    const list = sourcePlugins();
    if (tag === "全部") return list;
    return list.filter((p) => p.tags.includes(tag));
  });

  const currentPlugin = computed<PluginItem | undefined>(() => {
    const list = filteredSources();
    return list.find((p) => p.id === selectedPluginId()) ?? list[0];
  });

  const sortDramas = (list: Drama[]) => {
    const mode = sortMode();
    return [...list].sort((a, b) => {
      if (mode === "rating") return b.rating - a.rating;
      if (mode === "new") return b.year - a.year || b.totalEpisodes - a.totalEpisodes;
      return b.heatValue - a.heatValue;
    });
  };

  const browse=catalog(currentPlugin,()=>viewMode()==="plugin");
  const pluginDramas = computed(()=>browse.sort()?browse.rows():sortDramas(browse.rows()));
  const aggregateDramas = computed(()=>sortDramas(recommendations().filter(d=>
    (selectedFormat()==="全部"||d.format===selectedFormat()) && (selectedGenre()==="全部"||d.tags.includes(selectedGenre())))));
  const pluginCols = computed(() => {
    const pref = settings().cardColumns;
    return pref > 0 ? Math.max(3, Math.min(5, pref - 1)) : 4;
  });

  const aggCols = computed(() => {
    const pref = settings().cardColumns;
    return pref > 0 ? pref : 5;
  });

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
      {/* Top Header Strip */}
      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "baseline", gap: 12 }}>
          <Text style={{ fontSize: 22, fontWeight: "700", color: palette().inkStrong }}>
            分类片库
          </Text>
          <Text style={{ fontSize: 12, color: palette().inkMuted }}>
            已启用 {enabledSources().length} 个片源插件
          </Text>
        </View>

        <View style={{ flexDirection: "row", alignItems: "center", gap: 10 }}>
          {/* Sort Pill */}
          <View
            style={{
              flexDirection: "row",
              alignItems: "center",
              gap: 2,
              padding: 3,
              borderRadius: 999,
              backgroundColor: palette().bgSubtle,
            }}
          >
            {(
              [
                { id: "heat", label: "综合热度" },
                { id: "rating", label: "高分口碑" },
                { id: "new", label: "最新上线" },
              ] as { id: SortMode; label: string }[]
            ).map((item) => (
              <PillTab
                label={item.label}
                size="sm"
                active={sortMode() === item.id}
                onPress={() => sortMode.set(item.id)}
              />
            ))}
          </View>

          {/* View Mode Segmented Switcher */}
          <View
            style={{
              flexDirection: "row",
              alignItems: "center",
              gap: 2,
              padding: 3,
              borderRadius: 999,
              backgroundColor: palette().bgSurface,
            }}
          >
            <PillTab
              label="插件视图"
              icon="layers"
              size="sm"
              active={viewMode() === "plugin"}
              onPress={() => viewMode.set("plugin")}
            />
            <PillTab
              label="聚合视图"
              icon="grid"
              size="sm"
              active={viewMode() === "aggregate"}
              onPress={() => viewMode.set("aggregate")}
            />
          </View>
        </View>
      </View>

      {/* MODE 1: PLUGIN VIEW (Matte Architectural Desktop Split Layout) */}
      <If when={viewMode() === "plugin"}>
        <View style={{ flex: 1, flexDirection: "row", gap: 16 }}>
          {/* Left Source Sidebar */}
          <View
            style={{
              width: 244,
              borderRadius: 22,
              borderCurve: "continuous",
              backgroundColor: palette().bgSurface,
              boxShadow: palette().shadowCard,
              padding: 14,
              gap: 12,
            }}
          >
            <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
              <Text style={{ fontSize: 13, fontWeight: "600", color: palette().inkStrong }}>
                片源插件
              </Text>
              <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                {filteredSources().length} 个来源
              </Text>
            </View>

            {/* Source Tag Filter Chips */}
            <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 6 }}>
              <Each of={tagOptions()} key={x=>x}>{tag=><Chip label={tag()} active={sourceTagFilter()===tag()} onPress={()=>sourceTagFilter.set(tag())}/>}</Each>
            </View>

            {/* Plugin Source List */}
            <Scroll style={{ flex: 1 }} contentStyle={{ gap: 6 }}>
              <Each of={filteredSources()} key={(p) => p.id}>
                {(p) => {
                  const selected = () => currentPlugin()?.id === p().id;
                  return (
                    <Button
                      onPress={() => {
                        selectedPluginId.set(p().id);
                        browse.selection.set(p().entries[0] || "");
                      }}
                      style={{
                        flexDirection: "row",
                        alignItems: "center",
                        gap: 10,
                        padding: 10,
                        borderRadius: 14,
                        borderCurve: "continuous",
                        backgroundColor: selected()
                          ? palette().pillActiveBg
                          : "transparent",
                        opacity: p().enabled ? 1 : 0.48,
                        transitionProperty: "background-color, transform",
                        transitionDuration: motionMs(140),
                      }}
                      hoverStyle={{
                        backgroundColor: selected()
                          ? palette().pillActiveBg
                          : palette().bgSubtle,
                      }}
                      activeStyle={{ scale: 0.98 }}
                    >
                      <View
                        style={{
                          width: 34,
                          height: 34,
                          borderRadius: 10,
                          alignItems: "center",
                          justifyContent: "center",
                          backgroundColor: selected()
                            ? palette().btnPrimaryBg
                            : palette().bgElevated,
                        }}
                      >
                        <Text
                          style={{
                            fontSize: 13,
                            fontWeight: "700",
                            color: selected()
                              ? palette().btnPrimaryInk
                              : palette().inkPrimary,
                          }}
                        >
                          {p().shortGlyph}
                        </Text>
                      </View>
                      <View style={{ flex: 1, gap: 2 }}>
                        <Text
                          style={{
                            fontSize: 13,
                            fontWeight: selected() ? "600" : "500",
                            color: selected()
                              ? palette().pillActiveInk
                              : palette().inkPrimary,
                            numberOfLines: 1,
                          }}
                        >
                          {p().name}
                        </Text>
                        <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                          {p().tags.join(" · ") || p().entries.slice(0,2).join(" · ") || "仅支持搜索"}
                        </Text>
                      </View>
                    </Button>
                  );
                }}
              </Each>
            </Scroll>

            {/* Footer Link to Plugin Hub */}
            <Button
              onPress={() => openTab("plugins")}
              style={{
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "center",
                gap: 6,
                height: 34,
                borderRadius: 12,
                backgroundColor: palette().bgSubtle,
              }}
              hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
            >
              <Icon name="plugin" size={13} color={palette().inkSecondary} />
              <Text style={{ fontSize: 12, fontWeight: "500", color: palette().inkPrimary }}>
                管理与订阅更多片源
              </Text>
            </Button>
          </View>

          {/* Right Plugin Catalog Area */}
          <Scroll style={{ flex: 1 }} contentStyle={{ gap: 14, paddingBottom: 16 }}>
            <If when={currentPlugin()}>
              {(plug) => (
                <View style={{ gap: 14 }}>
                  {/* Selected Plugin Header Banner */}
                  <View
                    style={{
                      padding: 16,
                      borderRadius: 22,
                      borderCurve: "continuous",
                      backgroundColor: palette().bgSurface,
                      boxShadow: palette().shadowCard,
                      gap: 12,
                    }}
                  >
                    <View
                      style={{
                        flexDirection: "row",
                        alignItems: "center",
                        justifyContent: "space-between",
                        gap: 12,
                      }}
                    >
                      <View style={{ flexDirection: "row", alignItems: "center", gap: 12, flex: 1 }}>
                        <View
                          style={{
                            width: 42,
                            height: 42,
                            borderRadius: 13,
                            alignItems: "center",
                            justifyContent: "center",
                            backgroundColor: palette().bgElevated,
                          }}
                        >
                          <Text style={{ fontSize: 17, fontWeight: "700", color: palette().inkStrong }}>
                            {plug().shortGlyph}
                          </Text>
                        </View>
                        <View style={{ flex: 1, gap: 3 }}>
                          <View style={{ flexDirection: "row", alignItems: "baseline", gap: 8 }}>
                            <Text style={{ fontSize: 16, fontWeight: "700", color: palette().inkStrong }}>
                              {plug().name}
                            </Text>
                            <Text style={{ fontSize: 11, color: palette().inkMuted }}>
                              v{plug().version}
                            </Text>
                          </View>
                          <Text style={{ fontSize: 12, color: palette().inkSecondary, numberOfLines: 1 }}>
                            {plug().description}
                          </Text>
                        </View>
                      </View>

                      {/* Quick Content Entries for this Plugin */}
                      <View style={{ flexDirection: "row", alignItems: "center", gap: 6 }}>
                        <Each of={plug().entries} key={(e) => e}>
                          {(entry) => (
                            <Chip
                              label={entry()}
                              active={browse.entry() === entry()}
                              onPress={() => browse.selection.set(entry())}
                            />
                          )}
                        </Each>
                      </View>
                    </View>

                    <If when={browse.categories().length>0}>
                      <View style={{flexDirection:"row",flexWrap:"wrap",alignItems:"center",gap:8,paddingTop:10,borderTopWidth:1,borderColor:palette().borderSubtle}}>
                        <Text style={{fontSize:12,color:palette().inkMuted}}>插件目录</Text>
                        <Each of={browse.categories()} key={c=>c.id}>{c=><Chip label={c().label} active={browse.category()===c().id} onPress={()=>browse.category.set(c().id)}/>}</Each>
                      </View>
                    </If>
                    <If when={browse.labels().length>0}>
                      <View style={{flexDirection:"row",flexWrap:"wrap",gap:8}}>
                        <Chip label="全部" active={!browse.section()} onPress={()=>browse.section.set("")}/>
                        <Each of={browse.labels()} key={c=>c.id}>{c=><Chip label={c().label} active={browse.section()===c().id} onPress={()=>browse.section.set(c().id)}/>}</Each>
                      </View>
                    </If>
                    <FilterStrip filters={browse.filters()} values={browse.values}/>
                    <If when={browse.sorts().length>0}>
                      <View style={{flexDirection:"row",flexWrap:"wrap",gap:8}}>
                        <Chip label="默认排序" active={!browse.sort()} onPress={()=>browse.sort.set("")}/>
                        <Each of={browse.sorts()} key={c=>c.id}>{c=><Chip label={c().label} active={browse.sort()===c().id} onPress={()=>browse.sort.set(c().id)}/>}</Each>
                      </View>
                    </If>
                  </View>
                  <If when={!!browse.error()}><Text style={{fontSize:13,color:palette().danger}}>{browse.error()}</Text>
                    <CinemaButton label="重试" size="sm" onPress={browse.retry}/></If>
                  <If when={!pluginDramas().length && !browse.error()}><Text style={{padding:14,fontSize:13,color:palette().inkSecondary}}>
                    {browse.busy()?"正在读取片源…":plug().entries.length?"暂无内容":"该片源没有目录，请使用顶部搜索"}
                  </Text></If>

                  {/* Poster Grid */}
                  <View style={{ gap: 14 }}>
                    <Each of={chunkRows(pluginDramas(), pluginCols())} key="index">
                      {(row) => (
                        <View style={{ flexDirection: "row", gap: 14 }}>
                          <Each of={row()} key={(d) => d.id}>
                            {(drama) => (
                              <PosterCard
                                drama={drama()}
                                showSource={false}
                                onPlay={() =>
                                  playDramaFrom(drama().id)
                                }
                              />
                            )}
                          </Each>
                          <If when={row().length < pluginCols()}>
                            <Each of={Array.from({ length: pluginCols() - row().length })} key="index">
                              {() => <View style={{ flex: 1 }} />}
                            </Each>
                          </If>
                        </View>
                      )}
                    </Each>
                  </View>
                  <If when={!!browse.next()}><CinemaButton label={browse.busy()?"加载中…":"加载更多"} disabled={browse.busy()} onPress={browse.more}/></If>
                </View>
              )}
            </If>
            <If when={!currentPlugin()}><Text style={{padding:24,fontSize:14,color:palette().inkSecondary}}>没有可用片源，请先安装或启用插件。</Text></If>
          </Scroll>
        </View>
      </If>

      {/* MODE 2: AGGREGATE VIEW */}
      <If when={viewMode() === "aggregate"}>
        <Scroll style={{ flex: 1 }} contentStyle={{ gap: 16, paddingBottom: 18 }}>
          <View
            style={{
              padding: 18,
              borderRadius: 24,
              borderCurve: "continuous",
              backgroundColor: palette().bgSurface,
              boxShadow: palette().shadowCard,
              gap: 12,
            }}
          >
            <View style={{ flexDirection: "row", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
              <Text style={{ width: 42, fontSize: 12, color: palette().inkMuted }}>形式</Text>
              <Each of={formats()} key={(f) => f}>
                {(fmt) => (
                  <PillTab
                    label={fmt()}
                    size="sm"
                    active={selectedFormat() === fmt()}
                    onPress={() => selectedFormat.set(fmt())}
                  />
                )}
              </Each>
            </View>

            <View style={{ flexDirection: "row", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
              <Text style={{ width: 42, fontSize: 12, color: palette().inkMuted }}>题材</Text>
              <Each of={genres()} key={(g) => g}>
                {(genre) => (
                  <Chip
                    label={genre()}
                    active={selectedGenre() === genre()}
                    onPress={() => selectedGenre.set(genre())}
                  />
                )}
              </Each>
            </View>
          </View>

          <If when={!!homeError() || !aggregateDramas().length}><Text style={{fontSize:13,color:palette().inkSecondary}}>{homeLoading()?"正在加载…":homeError()||"暂无匹配内容"}</Text></If>
          <View style={{ gap: 14 }}>
            <Each of={chunkRows(aggregateDramas(), aggCols())} key="index">
              {(row) => (
                <View style={{ flexDirection: "row", gap: 14 }}>
                  <Each of={row()} key={(d) => d.id}>
                    {(drama) => (
                      <PosterCard
                        drama={drama()}
                        showSource
                        onPlay={() =>
                          playDramaFrom(drama().id)
                        }
                      />
                    )}
                  </Each>
                  <If when={row().length < aggCols()}>
                    <Each of={Array.from({ length: aggCols() - row().length })} key="index">
                      {() => <View style={{ flex: 1 }} />}
                    </Each>
                  </If>
                </View>
              )}
            </Each>
          </View>
          <CinemaButton label="刷新推荐" icon="refresh" disabled={homeLoading()} onPress={()=>void loadHome()}/>
        </Scroll>
      </If>
    </View>
  );
}
