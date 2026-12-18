import { effect, reduceMotion, Scroll, signal, Text, untracked, View } from "nsh";
import { Button, Dialog } from "nsh/base";
import type { Drama } from "../data/model";
import { call } from "../state/requests";
import { pluginError, type Programme } from "../bridge";
import {
  detailDramaId, lookup, fetchDetail, tracking, toggleTracking, reportError,
  favorites, following, followingKey, remoteReaction, remoteFavorites, liked,
  playDramaFrom,
  toggleFavorite,
} from "../state/store";
import { palette } from "../theme/tokens";
import { CinemaArtwork } from "../ui/CinemaArtwork";
import { Chip, CinemaButton } from "../ui/Controls";
import { Icon } from "../ui/Icon";
import { MotionSurface } from "../ui/Motion";

export function DetailModal() {
  const drama=signal<Drama|null>(null);
  const notice=signal("");
  const programmes=signal<Programme[]>([]);
  const actionError=signal("");
  const react=(d:Drama,key:"like"|"favorite"|"follow")=>{
    actionError.set("");const ticket=epoch;
    void remoteReaction(d,key).catch(e=>{if(ticket===epoch)actionError.set(pluginError(e));});
  };
  let epoch=0;
  effect(()=>{
    const id=detailDramaId(), ticket=++epoch;
    notice.set("");actionError.set("");programmes.set([]);
    const d=id?untracked(()=>lookup(id)):null;
    if(!d){if(id)drama.set(null);return;}
    drama.set(d);
    if(d.kind==="live" && d.methods.includes("live.getProgrammes")) {
      const from=Date.now();
      void call<Programme[]>(d.pluginId,"live.getProgrammes",{channelId:d.mediaId,from,to:from+24*3600000})
        .then(list=>{if(ticket===epoch)programmes.set(list);}).catch(e=>{if(ticket===epoch)notice.set(pluginError(e));});
    }
    if(d.kind!=="live" && !d.detail && !d.article) {
      notice.set("正在读取详情…");
      void fetchDetail(d).then(v=>{if(ticket===epoch){notice.set("");drama.set(v);}}).catch(e=>{if(ticket===epoch)notice.set(pluginError(e));});
    }
  });

  return (
    <Dialog
      open={detailDramaId() !== null && drama() !== null}
      animation={reduceMotion()?"none":"fade"}
      onClose={()=>{if(!detailDramaId()) drama.set(null);}}
      onOpenChange={(e) => {
        if (!e.open) detailDramaId.set(null);
      }}
      accessibilityLabel="剧集详情"
      backdropStyle={{
        backgroundColor: "rgba(6, 8, 12, 0.72)",
      }}
      style={{
        flex: 1,
        alignItems: "center",
        justifyContent: "center",
        pointerEvents: "box-none",
      }}
    >
      <If when={drama()}>
        {(d) => {
          const isFav = () => favorites().includes(d().id);
          return (
            <MotionSurface kind="modal" identity={d().id}
              style={{
                width: 560,
                borderRadius: 24,
                borderCurve: "continuous",
                overflow: "hidden",
                backgroundColor: palette().bgSurface,
                boxShadow: palette().shadowCinema,
              }}
            >
              {/* Atmospheric Hero Banner */}
              <View style={{ height: 180, backgroundColor: "#111319", overflow: "hidden" }}>
                <CinemaArtwork drama={d()} variant="stage" />
                <Button
                  accessibilityLabel="关闭详情"
                  onPress={() => detailDramaId.set(null)}
                  style={{
                    position: "absolute",
                    top: 14,
                    right: 14,
                    width: 32,
                    height: 32,
                    borderRadius: 16,
                    alignItems: "center",
                    justifyContent: "center",
                    backgroundColor: "#161922",
                  }}
                >
                  <Icon name="x" size={14} color="#f1f3f6" />
                </Button>

                <View
                  style={{
                    position: "absolute",
                    left: 20,
                    right: 20,
                    bottom: 16,
                    gap: 6,
                  }}
                >
                  <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                    <View
                      style={{
                        paddingHorizontal: 8,
                        paddingVertical: 2.5,
                        borderRadius: 6,
                        backgroundColor: "#232734",
                      }}
                    >
                      <Text style={{ fontSize: 11, fontWeight: "600", color: "#eceef2" }}>
                        {d().rating?d().rating.toFixed(1)+" 分":d().year?String(d().year):d().pluginName}
                      </Text>
                    </View>
                    <View
                      style={{
                        paddingHorizontal: 8,
                        paddingVertical: 2.5,
                        borderRadius: 6,
                        backgroundColor: "#1d202b",
                      }}
                    >
                      <Text style={{ fontSize: 11, color: "#cfd5e0" }}>{d().format}</Text>
                    </View>
                    <Text style={{ fontSize: 11, color: "#cfd5e0" }}>
                      {[d().rating || d().year?d().pluginName:"",d().item.badge].filter(Boolean).join(" · ")}
                    </Text>
                  </View>
                  <Text style={{ fontSize: 21, fontWeight: "700", color: "#f6f7fa" }}>
                    {d().title}
                  </Text>
                </View>
              </View>

              {/* Details Body */}
              <Scroll style={{maxHeight:300}} contentStyle={{ padding: 20, gap: 14 }}>
                <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 6 }}>
                  <Each of={d().tags} key={(t) => t}>
                    {(tag) => <Chip label={tag()} />}
                  </Each>
                </View>

                <Text style={{ fontSize: 13, lineHeight: 21, color: palette().inkSecondary }}>
                  {notice() || d().synopsis || "暂无简介"}
                </Text>

                <View
                  style={{
                    padding: 12,
                    borderRadius: 14,
                    backgroundColor: palette().bgSubtle,
                    gap: 6,
                  }}
                >
                  <Text style={{ fontSize: 12, color: palette().inkSecondary }}>
                    {[d().director?"导演："+d().director:"",d().cast.length?"主演："+d().cast.join(" / "):"",d().item.author?.name].filter(Boolean).join(" · ")}
                  </Text>
                  <Text style={{ fontSize: 12, color: palette().inkMuted }}>
                    {[d().year,d().region,d().publishedCount?"共 "+d().publishedCount+" 集":"",d().status,d().heat?"热度 "+d().heat:""].filter(Boolean).join(" · ")}
                  </Text>
                </View>

                <Each of={programmes()} key="index">{p=><Text style={{fontSize:12,color:palette().inkPrimary}}>{new Date(p().startAt).toLocaleString()} · {p().title}</Text>}</Each>
                <If when={d().kind!=="live" && d().methods.some(method=>method.startsWith("interact."))}>
                  <View style={{flexDirection:"row",flexWrap:"wrap",gap:6}}>
                    <If when={d().methods.includes("interact.like")}><Chip label={liked().includes(d().id)?"取消云端点赞":"云端点赞"} active={liked().includes(d().id)} onPress={()=>react(d(),"like")}/></If>
                    <If when={d().methods.includes("interact.favorite")}><Chip label={remoteFavorites().includes(d().id)?"取消云端收藏":"云端收藏"} active={remoteFavorites().includes(d().id)} onPress={()=>react(d(),"favorite")}/></If>
                    <If when={d().item.author && d().methods.includes("interact.follow")}><Chip label={following().includes(followingKey(d()))?"取消关注作者":"关注作者"} active={following().includes(followingKey(d()))} onPress={()=>react(d(),"follow")}/></If>
                  </View>
                  <If when={!!actionError()}><Text style={{fontSize:12,color:palette().danger}}>{actionError()}</Text></If>
                </If>
                <View style={{ flexDirection: "row", justifyContent: "flex-end", gap: 10 }}>
                  <If when={d().kind==="media"}><CinemaButton label={tracking().includes(d().id)?"取消追更":"追更"} onPress={()=>toggleTracking(d().id)}/>

                  <CinemaButton
                    label={isFav() ? "已在本地收藏" : "加入本地收藏"}
                    icon={isFav() ? "star-filled" : "star"}
                    variant={isFav() ? "mist" : "subtle"}
                    onPress={() => toggleFavorite(d().id)}
                  />
                  </If>
                  <If when={d().kind!=="article" || d().hasStreams}>
                  <CinemaButton
                    label="立即播放"
                    icon="play"
                    variant="primary"
                    onPress={() => {
                      const id = d().id;
                      detailDramaId.set(null);
                      void playDramaFrom(id);
                    }}
                  /></If>
                </View>
              </Scroll>
            </MotionSurface>
          );
        }}
      </If>
    </Dialog>
  );
}
