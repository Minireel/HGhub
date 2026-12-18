import { computed, effect, Scroll, signal, Text, View, Video } from "nsh";
import { Button, Input, Slider } from "nsh/base";
import type { Drama } from "../data/model";
import { usePlayback } from "../player/transport";
import { PlayerPopover } from "../player/PlayerOptions";
import {
  activeDrama,
  activeEpisode,
  addComment,
  cleanMode,
  currentTimeSec,
  customComments,
  activePlaylist, currentEpisode, switchPlaylist, loadMoreEpisodes, openSourceSwitch,
  recommendations, library, tracking, toggleTracking, liked, toggleLike,
  commentsMore, loadComments, loadReplies, commentLoading, commentError,
  onInputFocus, onInputBlur, toggleCommentLike, playerFullscreen,
  detailDramaId,
  drawerOpen, setDrawerOpen,
  drawerTab,
  favorites,
  isPlaying,
  miniPlayerMode,
  muted,
  volume,
  playbackSpeed,
  playDramaFrom,

  selectEpisode,
  settings,
  showToast,
  switchDramaByOffset,
  toastMessage,
  toggleFavorite,
  updateSettings,
  type DrawerTab,
} from "../state/store";
import { palette } from "../theme/tokens";
import { CinemaArtwork } from "../ui/CinemaArtwork";
import { CinemaSwitch, EqualizerBars, PillTab } from "../ui/Controls";
import { Icon, type IconName } from "../ui/Icon";
import { MotionSpinner, MotionSurface, motionMs, motionTime, settle, useExitPresence } from "../ui/Motion";

function formatClock(sec: number): string {
  const s = Math.max(0, Math.floor(sec));
  const h = Math.floor(s / 3600);
  const m = Math.floor(s / 60) % 60;
  const rem = s % 60;
  return (h ? h + ":" : "") + `${String(m).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
}

export function RecommendPage() {
  const epRangeIndex = signal<number>(Math.floor((activeEpisode() - 1) / 30));
  const commentDraft = signal<string>("");
  const player = usePlayback();
  const isMovie = computed(() => activeDrama().kind === "media");
  const canComment = computed(() => activeDrama().kind !== "live" && activeDrama().methods.includes("comments.list"));
  const allowComment = computed(() => canComment() && activeDrama().methods.includes("comments.send"));
  const isLiked = computed(() => liked().includes(activeDrama().id));
  const isTracked = computed(() => tracking().includes(activeDrama().id));
  const played = computed(() => {
    const d = activeDrama(), list = activePlaylist().id;
    const entry = library().find(e => e.pluginId===d.pluginId && e.mediaId===d.mediaId);
    return new Set((entry?.episodeProgress ?? (entry?.lastProgress ? [entry.lastProgress] : []))
      .filter(x => !x.playlistId || x.playlistId===list).map(x => x.episodeId));
  });
  const submitting = signal(false);
  async function sendDraft() {
    if (submitting() || !commentDraft().trim()) return;
    const id=activeDrama().id, draft=commentDraft();
    submitting.set(true);
    try {
      if (await addComment(id,draft) && activeDrama().id===id && draft===commentDraft()) commentDraft.set("");
    } finally { submitting.set(false); }
  }
  effect(() => {
    const id = activeDrama().id;
    if (id) commentDraft.set("");
  });
  const recommendationPosition=computed(()=>recommendations().findIndex(d=>d.id===activeDrama().id)+1);
  const isWide = player.wide;
  const drawerVisible=()=>drawerOpen() && !isWide();
  const drawerPresent=useExitPresence(drawerVisible,motionTime.drawer,isWide);
  let lastWheelAt = 0;

  // Keep episode range aligned when switching drama or episode
  effect(() => {
    const ep = activeEpisode();
    epRangeIndex.set(Math.floor((ep - 1) / 30));
  });

  const isFav = computed(() => favorites().includes(activeDrama().id));

  const epRanges = computed(() => {
    const total = activeDrama().totalEpisodes;
    const ranges: { idx: number; start: number; end: number; label: string }[] = [];
    for (let start = 1, idx = 0; start <= total; start += 30, idx++) {
      const end = Math.min(total, start + 29);
      ranges.push({ idx, start, end, label: `${start}-${end}` });
    }
    return ranges;
  });

  const visibleRanges = computed(() => {
    const all = epRanges();
    if (all.length <= 7) return all;
    const cur = epRangeIndex();
    const start = Math.max(0, Math.min(all.length - 7, cur - 3));
    return all.slice(start, start + 7);
  });

  const episodeRows = computed(() => {
    const total = activeDrama().totalEpisodes;
    const start = epRangeIndex() * 30 + 1;
    const end = Math.min(total, start + 29);
    const rows: number[][] = [];
    for (let i = start; i <= end; i += 5) {
      const row: number[] = [];
      for (let j = i; j < i + 5 && j <= end; j++) {
        row.push(j);
      }
      rows.push(row);
    }
    return rows;
  });

  const allComments = computed(() => customComments()[activeDrama().id] ?? []);
  const relatedDramas = computed(() => activeDrama().related);
  const visibleTabs = computed(() => {
    const list:{id:DrawerTab;label:string}[]=[{id:"episodes",label:isMovie()?"选集":"简介"}];
    if (canComment()) list.push({id:"comments",label:"剧评"});
    if (recommendations().length) list.push({id:"recommend",label:"推荐"});
    if (relatedDramas().length) list.push({id:"related",label:"相关"});
    return list;
  });
  effect(() => {
    if (!visibleTabs().some(t=>t.id===drawerTab())) drawerTab.set("episodes");
  });

  const handleStageWheel = (deltaY: number) => {
    if (player.panel() || miniPlayerMode()) return;
    const now = Date.now();
    if (now - lastWheelAt < 480 || Math.abs(deltaY) < 12) return;
    lastWheelAt = now;
    switchDramaByOffset(deltaY > 0 ? 1 : -1);
  };

  return (
    <View
      style={{
        flex: 1,
        flexDirection: "row",
        paddingLeft: isWide()?0:18,
        paddingRight: isWide()?0:18,
        paddingTop: isWide()?0:6,
        paddingBottom: isWide()?0:16,
        backgroundColor: palette().bgVoid,
      }}
    >
      {/* MAIN CINEMA STAGE (Always deep dark stage, matching MiniReel screenshots 1-3!) */}
      <View
        onWheel={(e) => handleStageWheel(e.delta.y)}
        onMouseMove={player.wake}
        onMouseEnter={player.wake}
        style={{
          flex: 1,
          borderRadius: isWide()?0:24,
          borderCurve: "continuous",
          overflow: "hidden",
          backgroundColor: "#111319",
          boxShadow: palette().shadowCinema,
        }}
      >
        <If when={player.media()} else={<CinemaArtwork drama={activeDrama()} variant="stage" borderRadius={isWide()?0:24} />}>
          {(m) => (
            <Video
              ref={(node)=>player.attach(node)}
              src={m().url}
              style={{ position:"absolute",top:0,bottom:0,left:0,right:0,objectFit:"contain",backgroundColor:"#07080b" }}
              muted={muted()} volume={volume()/100} paused={player.paused()}
              rate={parseFloat(playbackSpeed())} controls={false} progressUpdateInterval={200}
              onLoad={(e)=>player.onLoad(e.duration)}
              onProgress={(e)=>player.onProgress(e.currentTime,e.duration)}
              onBuffer={(e)=>player.buffering.set(e.isBuffering)}
              onError={(e)=>player.broken(e.message)} onEnd={player.onEnd}
            />
          )}
        </If>

        {/* Subtle Dark Cinema Top Wash */}
        <View
          style={{
            pointerEvents: "none",
            position: "absolute",
            top: 0,
            left: 0,
            right: 0,
            height: 88,
            opacity: player.controls()?1:0,
            transitionProperty:"opacity",transitionDuration:motionMs(motionTime.press),
            backgroundImage:
              "linear-gradient(180deg, rgba(11,13,18,0.72) 0%, rgba(11,13,18,0.22) 60%, rgba(11,13,18,0) 100%)",
          }}
        />

        <If when={player.caption()}>
          {(caption)=>(
            <View style={{pointerEvents:"none",position:"absolute",bottom:player.controls()&&!miniPlayerMode()?158:24,
              left:16,right:16,alignItems:"center"}}>
              <View style={{maxWidth:"92%",paddingHorizontal:16,paddingVertical:7,borderRadius:12,backgroundColor:"rgba(9,11,18,.74)"}}>
                <Text style={{fontSize:miniPlayerMode()?14:playerFullscreen()?24:18,textAlign:"center",color:"#fafafa"}}>
                  {caption()}
                </Text>
              </View>
            </View>
          )}
        </If>
        <If when={miniPlayerMode()}>
          <View desktop={{windowDrag:true}} style={{position:"absolute",top:0,left:0,right:118,height:50}} />
        </If>
        <If when={player.controls() || cleanMode() || toastMessage()}>
        {/* TOP STAGE OVERLAY BAR */}
        <View
          style={{
            position: "absolute",
            top: 16,
            left: 18,
            right: 18,
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
          }}
        >
          <View />

          {/* Top-Center: Clean Matte Toast Pill (matches Screenshot 2!) */}
          <If when={toastMessage()}>
            {(msg) => (
              <MotionSurface kind="toast" identity={msg()}
                style={{
                  paddingHorizontal: 18,
                  paddingVertical: 8,
                  borderRadius: 999,
                  backgroundColor: palette().isDark ? "#1c1f2a" : "#f4f2ec",
                  boxShadow: "0 10px 28px rgba(0,0,0,0.34)",
                }}
              >
                <Text
                  style={{
                    fontSize: 13,
                    fontWeight: "500",
                    color: palette().inkStrong,
                  }}
                >
                  {msg()}
                </Text>
              </MotionSurface>
            )}
          </If>

          {/* Top-Right: Clean Mode + Reopen Drawer Pill (exact Screenshot 3!) */}
          <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
            <If when={isWide()}>
              <StagePill icon="win-restore" label={miniPlayerMode()?"还原":"退出全屏"} onPress={player.leaveMode} />
            </If>
            <If when={!miniPlayerMode()}>
            <StagePill
              icon="eye-off"
              label={cleanMode() ? "退出清屏" : "清屏"}
              active={cleanMode()}
              onPress={() => {
                cleanMode.update((v) => !v);
                showToast(cleanMode() ? "已进入纯净清屏模式 (按 C 退出)" : "已恢复界面显示");
              }}
            />
            </If>
            <If when={!drawerOpen() && !isWide()}>
              <StagePill
                icon="sidebar"
                label="选集"
                onPress={() => setDrawerOpen(true)}
              />
            </If>
          </View>
        </View>

        </If>
        <View style={{position:"absolute",top:miniPlayerMode()?46:76,left:20,
          right:miniPlayerMode()?20:92,bottom:miniPlayerMode()?58:128,alignItems:"center",justifyContent:"center",gap:10}}>
          <If when={player.mpv()} else={
            <If when={player.failed()} else={
              <If when={player.busy() || player.buffering() && !player.paused()} else={
                <Button accessibilityLabel={isPlaying()?"暂停播放":"开始播放"}
                  onPress={()=>{ if (player.panel()) player.openPanel(null);
                    else isPlaying.update(v=>!v); player.wake(); }}
                  style={{position:"absolute",top:0,left:0,right:0,bottom:0,alignItems:"center",justifyContent:"center"}}>
                  <View style={{width:68,height:68,borderRadius:34,alignItems:"center",justifyContent:"center",
                    backgroundColor:"rgba(22,24,32,0.64)",borderWidth:1,borderColor:"rgba(255,255,255,0.16)",
                    opacity:isPlaying()?0:1,transitionProperty:"opacity",transitionDuration:motionMs(180)}}>
                    <Icon name="play" size={24} color="#f6f7fa" />
                  </View>
                </Button>
              }>
                <MotionSurface kind="state" style={{alignItems:"center",gap:9,padding:15,borderRadius:16,backgroundColor:"rgba(14,16,24,.74)"}}>
                  <MotionSpinner color="#dfc080"/>
                  <Text style={{color:"#eceef2",fontSize:13}}>{player.busy()?"正在解析播放地址…":"正在缓冲…"}</Text>
                </MotionSurface>
              </If>
            }>
              <MotionSurface kind="state" style={{maxWidth:470,alignItems:"center",gap:12,padding:16,borderRadius:18,backgroundColor:"rgba(13,15,22,.91)"}}>
                <Text style={{fontSize:13,color:"#f1f3f6",lineHeight:20,numberOfLines:3,textAlign:"center"}}>{player.failed()}</Text>
                <If when={player.choices()?.external}>
                  {(t)=><Text style={{color:"#bfc9dd",fontSize:12,numberOfLines:2}}>{t().app||"外部应用"} · {t().url.split("?")[0].split("#")[0]}</Text>}
                </If>
                <View style={{flexDirection:"row",alignItems:"center",justifyContent:"center",flexWrap:"wrap",gap:8}}>
                  <If when={!currentEpisode()?.locked}><StagePill icon="refresh" label="重试" onPress={player.retry}/></If>
                  <If when={player.choices()?.external}>
                    <StagePill label="确认用外部应用打开" active onPress={player.confirmExternal}/>
                  </If>
                  <If when={player.media()}>
                    <StagePill icon="play" label="兼容播放" active onPress={player.compatibility}/>
                  </If>
                  <If when={player.choices()}>
                    <StagePill icon="sliders" label="切换线路" onPress={()=>{if (miniPlayerMode()) player.leaveMode(); player.openPanel("lines");}}/>
                  </If>
                  <If when={isMovie()}><StagePill label="换源" onPress={openSourceSwitch}/></If>
                </View>
              </MotionSurface>
            </If>
          }>
            <StagePill icon="win-restore" label="正在兼容窗口播放 · 返回内嵌" onPress={player.leaveCompatibility} />
          </If>
        </View>

        {/* BOTTOM META + SCRUBBER + DESKTOP PLAYER CONTROLS */}
        <If when={player.controls()}>
          <MotionSurface kind="control"
            style={{
              position: "absolute",
              left: 0,
              right: 0,
              bottom: 0,
              paddingHorizontal: 22,
              paddingTop: 22,
              paddingBottom: 14,
              backgroundImage:
                "linear-gradient(180deg, rgba(11,13,18,0) 0%, rgba(11,13,18,0.78) 44%, rgba(11,13,18,0.96) 100%)",
              gap: 10,
            }}
          >
            <If when={!miniPlayerMode()}>
            {/* Title + Rating & Tag pills */}
            <View style={{ gap: 6, marginRight: 78, pointerEvents: "none" }}>
              <Text
                style={{
                  fontSize: 19,
                  fontWeight: "600",
                  color: "#f6f7fa",
                  letterSpacing: 0.2,
                  numberOfLines: 1,
                }}
              >
                {activeDrama().title}
              </Text>
              <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                <View
                  style={{
                    paddingHorizontal: 8,
                    paddingVertical: 2.5,
                    borderRadius: 6,
                    backgroundColor: "#262a36",
                  }}
                >
                  <Text style={{ fontSize: 11, fontWeight: "600", color: "#eceef2" }}>
                    {activeDrama().rating ? activeDrama().rating.toFixed(1)+" 分" : activeDrama().format}
                  </Text>
                </View>
                <View
                  style={{
                    paddingHorizontal: 8,
                    paddingVertical: 2.5,
                    borderRadius: 6,
                    backgroundColor: "#202430",
                  }}
                >
                  <Text style={{ fontSize: 11, color: "#cfd5e0" }}>
                    {activeDrama().tags[0] || activeDrama().genres[0] || activeDrama().status || "正在观看"}
                  </Text>
                </View>
                <Text style={{ fontSize: 11, color: "#989ea9" }}>
                  {isMovie()?(currentEpisode()?.label || currentEpisode()?.title || "第 "+activeEpisode()+" / "+activeDrama().totalEpisodes+" 集")+" · ":""}{activeDrama().pluginName}
                </Text>
              </View>
            </View>

            </If>
            <If when={activeDrama().kind!=="live"}>
            {/* Native Scrubbable Progress Bar */}
            <Slider
              min={0}
              max={Math.max(1,player.duration())}
              step={0.1}
              value={player.duration()>0?player.bufferedTime():0}
              disabled={!player.canSeek()}
              accessibilityLabel="播放进度"
              onChange={(e)=>{ if (typeof e.value==="number") player.progressPreview.set(e.value); }}
              onChangeEnd={(e)=>{ if (typeof e.value==="number") player.seek(e.value); }}
              trackStyle={{ height: 14, justifyContent: "center" }}
              indicatorStyle={{
                height: 3.5,
                borderRadius: 2,
                backgroundColor: "rgba(255, 255, 255, 0.20)",
              }}
              rangeStyle={{
                height: 3.5,
                borderRadius: 2,
                backgroundColor: "#f2f4f8",
              }}
              thumbStyle={{
                width: 11,
                height: 11,
                borderRadius: 6,
                backgroundColor: "#ffffff",
                boxShadow: "0 0 8px rgba(255,255,255,0.45)",
              }}
            />

            </If>
            {/* Bottom Controls Row */}
            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "space-between",
              }}
            >
              {/* Left Playback Controls */}
              <View style={{ flexDirection: "row", alignItems: "center", gap: 10 }}>
                <ControlIconButton
                  icon={isPlaying() ? "pause" : "play"}
                  label={isPlaying() ? "暂停" : "播放"}
                  onPress={() => isPlaying.update((v) => !v)}
                />
                <If when={player.canNext()}>
                <ControlIconButton
                  icon="next"
                  label="下一集"
                  onPress={() => player.advance()}
                />
                </If>
                <View style={{ flexDirection: "row", alignItems: "center", gap: 4 }}>
                  <Text style={{ fontSize: 12, fontWeight: "500", color: "#eceef2" }}>
                    {activeDrama().kind==="live"?"直播":formatClock(player.bufferedTime())}
                  </Text>
                  <Text style={{ fontSize: 12, color: "rgba(236,238,242,0.45)" }}>
                    {activeDrama().kind==="live"?"":"/ "+(player.duration()>0?formatClock(player.duration()):"--:--")}
                  </Text>
                </View>

              </View>

              {/* Right Cinema Controls */}
              <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                <If when={!miniPlayerMode()}>
                  <If when={player.media()?.playback.skip?.introEndSec && currentTimeSec()<(player.media()?.playback.skip?.introEndSec || 0)}>
                    <ControlChip label="跳过片头" gold onPress={()=>player.seek(player.media()?.playback.skip?.introEndSec||0)} />
                  </If>
                  <PlayerPopover player={player} kind="options" trigger={
                    <ControlIconButton icon="sliders" label="播放设置" active={player.panel()==="options"}/>
                  }/>
                  <PlayerPopover player={player} kind="lines" trigger={
                    <ControlChip label={player.label().slice(0,12)} actionLabel="切换播放线路" active={player.panel()==="lines"}/>
                  }/>
                  <PlayerPopover player={player} kind="speed" trigger={
                    <ControlChip label={playbackSpeed()} actionLabel="选择播放倍速" active={player.panel()==="speed"}/>
                  }/>
                </If>
                <PlayerPopover player={player} kind="volume" trigger={
                  <ControlIconButton icon={muted() ? "volume-mute" : "volume"} label="调节音量"
                    active={player.panel()==="volume"} />
                }/>
                <ControlIconButton
                  icon="pip"
                  label={miniPlayerMode()?"退出小窗":"桌面小窗置顶"}
                  active={miniPlayerMode()}
                  onPress={() => player.enterMode("mini")}
                />
                <ControlIconButton icon="expand" label={playerFullscreen()?"退出全屏":"全屏"}
                  active={playerFullscreen()} onPress={()=>player.enterMode("full")}/>
              </View>
            </View>
          </MotionSurface>
        </If>

        {/* Recommendations are navigation, distinct from episode transport. */}
        <If when={player.controls() && recommendations().length>1 && !miniPlayerMode()}>
          <View testID="recommendation-rail" style={{
            position:"absolute", left:18, top:"50%", transform:[{translateY:-36}], width:36,
            alignItems:"center",paddingVertical:3,gap:2,borderRadius:18,borderCurve:"continuous",
            borderWidth:1,borderColor:"rgba(255,255,255,0.12)",backgroundColor:"rgba(21,23,33,.84)",
            boxShadow:"0 4px 16px rgba(0,0,0,.30)",
          }}>
            <ControlIconButton icon="chevron-up" label="上一部推荐剧"
              onPress={()=>{player.openPanel(null);switchDramaByOffset(-1);}}/>
            <Text style={{fontSize:9,color:"#bac4d8",numberOfLines:1,pointerEvents:"none"}}>
              {recommendationPosition()?recommendationPosition()+"/"+recommendations().length:recommendations().length+" 部"}
            </Text>
            <ControlIconButton icon="chevron-down" label="下一部推荐剧"
              onPress={()=>{player.openPanel(null);switchDramaByOffset(1);}}/>
          </View>
        </If>

        {/* RIGHT-EDGE VERTICAL FLOATING ACTION RAIL (Exact MiniReel layout!) */}
        <If when={player.controls() && !miniPlayerMode()}>
          <View
            style={{
              position: "absolute",
              right: 18,
              bottom: 102,
              alignItems: "center",
              gap: 14,
            }}
          >
            <If when={isMovie()}>
            <StageRailButton
              icon={isFav() ? "star-filled" : "star"}
              label={isFav() ? "已收藏" : "收藏"}
              active={isFav()}
              activeColor="#e8c474"
              lightCircle={isFav()}
              onPress={() => toggleFavorite(activeDrama().id)}
            />
            </If>
            <If when={activeDrama().methods.includes("interact.like") && activeDrama().kind!=="live"}>
              <StageRailButton icon={isLiked()?"heart-filled":"heart"} activeColor="#f18391"
                label={isLiked()?"已喜欢":"喜欢"} active={isLiked()} onPress={()=>toggleLike(activeDrama().id)}/>
            </If>
            <If when={canComment()}>
            <StageRailButton
              icon="comment"
              label="剧评"
              onPress={() => {
                if (isWide()) player.leaveMode();
                setDrawerOpen(true);
                drawerTab.set("comments");
              }}
            />
            </If>
            <StageRailButton
              icon="info"
              label="详情"
              onPress={() => detailDramaId.set(activeDrama().id)}
            />
          </View>
        </If>

      </View>

      {/* RIGHT COLLAPSIBLE DRAWER (Exact MiniReel Screenshots 1 & 2!) */}
      <View testID="player-drawer-space"
        accessibilityElementsHidden={!drawerVisible()}
        importantForAccessibility={drawerVisible()?"auto":"no-hide-descendants"}
        style={{
          width:drawerVisible()?350:0,flexShrink:0,overflow:"hidden",
          pointerEvents:drawerVisible()?"auto":"none",
        }}>
      <If when={drawerPresent() && !isWide()}>
        <View testID="player-drawer-panel"
          style={{
            position:"absolute",top:0,bottom:0,right:0,width:336,
            opacity:drawerVisible()?1:0,
            transform:[{translateX:drawerVisible()?0:12}],
            transitionProperty:"opacity, transform",transitionDuration:motionMs(motionTime.drawer),transitionTimingFunction:settle,
            borderRadius: 24,
            borderCurve: "continuous",
            backgroundColor: palette().bgSurface,
            boxShadow: palette().shadowCard,
            overflow: "hidden",
          }}
        >
          {/* Drawer Header Tabs + Collapse Button */}
          <View
            style={{
              paddingHorizontal: 14,
              paddingTop: 14,
              paddingBottom: 10,
              flexDirection: "row",
              alignItems: "center",
              justifyContent: "space-between",
            }}
          >
            <View style={{ flexDirection: "row", alignItems: "center", gap: 4 }}>
              <Each of={visibleTabs()} key={t=>t.id}>
                {(tab)=><PillTab label={tab().label} size="sm" active={drawerTab()===tab().id}
                  onPress={()=>drawerTab.set(tab().id)} />}
              </Each>
            </View>

            <Button
              accessibilityLabel="收起侧栏"
              onPress={() => setDrawerOpen(false)}
              style={{
                width: 30,
                height: 30,
                borderRadius: 15,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: palette().bgSubtle,
              }}
              hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
            >
              <Icon name="sidebar" size={14} color={palette().inkSecondary} />
            </Button>
          </View>

          <MotionSurface kind="drawerTab" identity={drawerTab()} style={{flex:1}}>
          {/* TAB 1: EPISODES (选集) */}
          <If when={drawerTab() === "episodes"}>
            <Scroll style={{ flex: 1 }} contentStyle={{ paddingHorizontal: 14, paddingBottom: 16, gap: 12 }}>
              {/* Mini Drama Info Card */}
              <View
                style={{
                  flexDirection: "row",
                  gap: 12,
                  padding: 12,
                  borderRadius: 16,
                  borderCurve: "continuous",
                  backgroundColor: palette().bgSubtle,
                }}
              >
                <View
                  style={{
                    width: 62,
                    height: 84,
                    borderRadius: 10,
                    overflow: "hidden",
                    backgroundColor: "#14161e",
                  }}
                >
                  <CinemaArtwork drama={activeDrama()} variant="thumb" borderRadius={10} />
                  <View
                    style={{
                      position: "absolute",
                      bottom: 4,
                      left: 4,
                      right: 4,
                    }}
                  >
                    <Text
                      style={{ fontSize: 10, fontWeight: "700", color: "#f6f7fa", numberOfLines: 1 }}
                    >
                      {activeDrama().shortTitle}
                    </Text>
                  </View>
                </View>

                <View style={{ flex: 1, gap: 4, justifyContent: "center" }}>
                  <Text
                    style={{ fontSize: 14, fontWeight: "600", color: palette().inkStrong, numberOfLines: 1 }}
                  >
                    {activeDrama().title}
                  </Text>
                  <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                    <Text style={{ fontSize: 12, fontWeight: "600", color: palette().inkPrimary }}>
                      {activeDrama().rating ? activeDrama().rating.toFixed(1)+" 分" : activeDrama().format}
                    </Text>
                    <Text style={{ fontSize: 12, color: palette().inkMuted }}>
                      {isMovie()?activeDrama().totalEpisodes+"集":activeDrama().pluginName}
                    </Text>
                  </View>
                  <Text
                    style={{ fontSize: 11, lineHeight: 16, color: palette().inkSecondary, numberOfLines: 2 }}
                  >
                    {activeDrama().synopsis}
                  </Text>
                </View>
              </View>

              <If when={isMovie()} else={
                <Text style={{fontSize:14,color:palette().inkPrimary,lineHeight:23}}>
                  {activeDrama().synopsis || activeDrama().tagline}
                </Text>
              }>
              <View style={{flexDirection:"row",alignItems:"center",gap:8}}>
                <PillTab size="sm" label="换源" active={false} onPress={openSourceSwitch}/>
                <PillTab size="sm" label={isTracked()?"已追更":"追更"} active={isTracked()}
                  onPress={()=>toggleTracking(activeDrama().id)}/>
                <If when={activeDrama().playlists.length>1}>
                  <Scroll horizontal scrollbar={false} style={{height:36,flex:1}} contentStyle={{flexDirection:"row",alignItems:"center",gap:4}}>
                    <Each of={activeDrama().playlists} key={x=>x.id}>
                      {(list)=><PillTab size="sm" label={list().label||list().id} active={activePlaylist().id===list().id}
                        onPress={()=>switchPlaylist(list().id)} />}
                    </Each>
                  </Scroll>
                </If>
              </View>
              {/* Auto-Play Next Switch Row */}
              <View
                style={{
                  flexDirection: "row",
                  alignItems: "center",
                  justifyContent: "space-between",
                  paddingHorizontal: 14,
                  paddingVertical: 11,
                  borderRadius: 14,
                  backgroundColor: palette().bgSubtle,
                }}
              >
                <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                  <Icon name="sparkles" size={14} color={palette().accentMist} />
                  <Text style={{ fontSize: 13, fontWeight: "500", color: palette().inkPrimary }}>
                    自动连播下一集
                  </Text>
                </View>
                <CinemaSwitch
                  checked={settings().autoNext}
                  accessibilityLabel="自动连播下一集"
                  onChange={(next) => {
                    updateSettings({ autoNext: next });
                    showToast(next ? "已开启自动连播下一集" : "已关闭自动连播");
                  }}
                />
              </View>

              {/* Episode Range Pills */}
              <Scroll
                horizontal
                scrollbar={false}
                style={{ height: 34 }}
                contentStyle={{ flexDirection: "row", alignItems: "center", gap: 6, paddingVertical: 2 }}
              >
                <Each of={visibleRanges()} key={(r) => r.idx}>
                  {(r) => {
                    const active = () => r().idx === epRangeIndex();
                    return (
                      <Button
                        onPress={() => epRangeIndex.set(r().idx)}
                        style={{
                          paddingHorizontal: 11,
                          paddingVertical: 5,
                          borderRadius: 999,
                          backgroundColor: active() ? palette().pillActiveBg : "transparent",
                          borderWidth: active() && !palette().isDark ? 1 : 0,
                          borderColor: palette().borderSubtle,
                        }}
                        hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
                      >
                        <Text
                          style={{
                            fontSize: 11,
                            fontWeight: active() ? "600" : "500",
                            color: active() ? palette().pillActiveInk : palette().inkSecondary,
                          }}
                        >
                          {r().label}
                        </Text>
                      </Button>
                    );
                  }}
                </Each>
              </Scroll>

              {/* 5-Column Episode Grid */}
              <View style={{ gap: 8 }}>
                <Each of={episodeRows()} key="index">
                  {(row) => (
                    <View style={{ flexDirection: "row", gap: 8 }}>
                      <Each of={row()} key={(n) => n}>
                        {(ep) => {
                          const current = () => ep() === activeEpisode();
                          const item = () => activePlaylist().episodes[ep()-1];
                          const watched = () => item()?.locked || played().has(item()?.id);
                          const label = () => item()?.label || item()?.title || String(ep());
                          return (
                            <Button
                              accessibilityLabel={label()}
                              tooltip={item()?.lockReason || label()}
                              onPress={() => current() && !item()?.locked ? isPlaying.set(true) : selectEpisode(ep())}
                              style={{
                                flex: 1,
                                height: 42,
                                borderRadius: 12,
                                borderCurve: "continuous",
                                alignItems: "center",
                                justifyContent: "center",
                                backgroundColor: current()
                                  ? palette().btnPrimaryBg
                                  : palette().bgSubtle,
                                transitionProperty: "background-color, transform",
                                transitionDuration: motionMs(130),
                              }}
                              hoverStyle={{
                                backgroundColor: current()
                                  ? palette().btnPrimaryBgHover
                                  : palette().bgSubtleHover,
                              }}
                              activeStyle={{ scale: 0.94 }}
                            >
                              <If
                                when={current()}
                                else={
                                  <Text
                                    style={{
                                      fontSize: 12,numberOfLines:1,
                                      fontWeight: watched() ? "400" : "500",
                                      color: watched()
                                        ? palette().inkMuted
                                        : palette().inkPrimary,
                                    }}
                                  >
                                    {item()?.locked?"锁定":label().length<=5?label():ep()}
                                  </Text>
                                }
                              >
                                <EqualizerBars
                                  color={palette().btnPrimaryInk}
                                  active={isPlaying()}
                                />
                              </If>
                            </Button>
                          );
                        }}
                      </Each>
                    </View>
                  )}
                </Each>
              </View>
              <If when={activePlaylist().next}>
                <PillTab label="加载更多剧集" size="sm" active={false} onPress={loadMoreEpisodes}/>
              </If>
              </If>
            </Scroll>
          </If>

          {/* TAB 2: COMMENTS (剧评) */}
          <If when={drawerTab() === "comments"}>
            <View style={{ flex: 1 }}>
              <Scroll style={{ flex: 1 }} contentStyle={{ paddingHorizontal: 14, paddingBottom: 14, gap: 10 }}>
                <If when={commentLoading() || commentError() || !allComments().length}>
                  <Text style={{fontSize:13,color:palette().inkSecondary}}>
                    {commentError() || (commentLoading()?"加载剧评中…":"暂无剧评")}
                  </Text>
                </If>
                <If when={commentError()}><PillTab label="重新加载" active={false} onPress={()=>loadComments()}/></If>
                <Each of={allComments()} key={(c) => c.id}>
                  {(c) => (
                    <View
                      style={{
                        padding: 12,marginLeft:c().parentId?14:0,
                        borderRadius: 14,
                        backgroundColor: palette().bgSubtle,
                        gap: 6,
                      }}
                    >
                      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
                        <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                          <View
                            style={{
                              width: 22,
                              height: 22,
                              borderRadius: 11,
                              alignItems: "center",
                              justifyContent: "center",
                              backgroundColor: c().avatarColor,
                            }}
                          >
                            <Text style={{ fontSize: 10, fontWeight: "700", color: "#111319" }}>
                              {c().author.slice(0, 1)}
                            </Text>
                          </View>
                          <Text style={{ fontSize: 12, fontWeight: "600", color: palette().inkPrimary }}>
                            {c().author}
                          </Text>
                          <If when={c().episodeTag}>
                            {(tag) => (
                              <Text style={{ fontSize: 10, color: palette().inkMuted }}>{tag()}</Text>
                            )}
                          </If>
                        </View>
                        <Text style={{ fontSize: 10, color: palette().inkMuted }}>{c().time}</Text>
                      </View>
                      <Text style={{ fontSize: 12, lineHeight: 18, color: palette().inkSecondary }}>
                        {c().content}
                      </Text>
                      <View style={{flexDirection:"row",alignItems:"center",gap:8}}>
                        <If when={activeDrama().methods.includes("comments.like")}>
                          <PillTab label={(c().liked?"已赞 ":"赞 ")+c().likes} active={!!c().liked}
                            size="sm" onPress={()=>toggleCommentLike(c().id)}/>
                        </If>
                        <If when={!!c().replyCount}>
                          <PillTab label={"回复 "+c().replyCount} active={false} size="sm" onPress={()=>loadReplies(c().id)}/>
                        </If>
                      </View>
                    </View>
                  )}
                </Each>
                <If when={commentsMore() && !commentLoading()}>
                  <PillTab label="更多剧评" active={false} size="sm" onPress={()=>loadComments(true)}/>
                </If>
              </Scroll>

              <If when={allowComment()}>
              {/* Comment Input Footer */}
              <View
                style={{
                  padding: 12,
                  borderTopWidth: 1,
                  borderColor: palette().borderSubtle,
                  flexDirection: "row",
                  alignItems: "center",
                  gap: 8,
                }}
              >
                <Input
                  value={commentDraft()}
                  placeholder="发一条剧评参与讨论..."
                  onChange={(e) => commentDraft.set(e.value)}
                  onSubmit={sendDraft} onFocus={onInputFocus} onBlur={onInputBlur}
                  style={{
                    flex: 1,
                    height: 34,
                    paddingHorizontal: 12,
                    borderRadius: 999,
                    fontSize: 12,
                    backgroundColor: palette().bgSubtle,
                    color: palette().inkPrimary,
                    placeholderColor: palette().inkMuted,
                  }}
                />
                <Button
                  onPress={sendDraft} disabled={submitting()}
                  style={{
                    height: 34,
                    paddingHorizontal: 14,
                    borderRadius: 999,
                    alignItems: "center",
                    justifyContent: "center",
                    backgroundColor: palette().btnPrimaryBg,
                  }}
                >
                  <Text style={{ fontSize: 12, fontWeight: "600", color: palette().btnPrimaryInk }}>
                    发送
                  </Text>
                </Button>
              </View>
              </If>
            </View>
          </If>

          {/* TAB 3 & 4: RECOMMEND QUEUE / RELATED */}
          <If when={drawerTab() === "recommend" || drawerTab() === "related"}>
            <Scroll style={{ flex: 1 }} contentStyle={{ paddingHorizontal: 14, paddingBottom: 16, gap: 10 }}>
              <Each of={drawerTab() === "recommend" ? recommendations() : relatedDramas()} key={(d) => d.id}>
                {(d) => <DrawerDramaRow drama={d()} active={d().id === activeDrama().id} />}
              </Each>
            </Scroll>
          </If>
          </MotionSurface>
        </View>
      </If>
      </View>
    </View>
  );
}

function DrawerDramaRow(props: { drama: Drama; active: boolean }) {
  return (
    <Button
      onPress={() => playDramaFrom(props.drama.id, {feed:true})}
      style={{
        flexDirection: "row",
        gap: 11,
        padding: 10,
        borderRadius: 16,
        borderCurve: "continuous",
        backgroundColor: props.active ? palette().pillActiveBg : palette().bgSubtle,
        borderWidth: 1,
        borderColor: props.active ? palette().borderStrong : "transparent",
        transitionProperty: "background-color, transform",
        transitionDuration: motionMs(140),
      }}
      hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
      activeStyle={{ scale: 0.98 }}
    >
      <View
        style={{
          width: 56,
          height: 76,
          borderRadius: 10,
          overflow: "hidden",
          backgroundColor: "#14161e",
        }}
      >
        <CinemaArtwork drama={props.drama} variant="thumb" borderRadius={10} />
      </View>
      <View style={{ flex: 1, justifyContent: "space-between", paddingVertical: 2 }}>
        <View style={{ gap: 3 }}>
          <Text
            style={{ fontSize: 13, fontWeight: "600", color: palette().inkStrong, numberOfLines: 1 }}
          >
            {props.drama.shortTitle}
          </Text>
          <Text style={{ fontSize: 11, lineHeight: 15, color: palette().inkSecondary, numberOfLines: 2 }}>
            {props.drama.tagline}
          </Text>
        </View>
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <Text style={{ fontSize: 11, fontWeight: "600", color: palette().inkSecondary }}>
            {props.drama.rating?props.drama.rating.toFixed(1)+" 分":props.drama.pluginName} · {props.drama.totalEpisodes?props.drama.totalEpisodes+"集":props.drama.format}
          </Text>
          <Text style={{ fontSize: 10, color: palette().inkMuted }}>{props.drama.pluginName}</Text>
        </View>
      </View>
    </Button>
  );
}

function StagePill(props: {
  icon?: IconName;
  label: string;
  active?: boolean;
  onPress: () => void;
}) {
  return (
    <Button
      onPress={props.onPress}
      style={{
        flexDirection: "row",
        alignItems: "center",
        gap: 6,
        height: 32,
        paddingHorizontal: 13,
        borderRadius: 999,
        backgroundColor: props.active ? "#f1f3f6" : "#181b24",
        transitionProperty: "background-color, transform",
        transitionDuration: motionMs(150),
      }}
      hoverStyle={{
        backgroundColor: props.active ? "#ffffff" : "#222633",
      }}
      activeStyle={{ scale: 0.95 }}
    >
      <If when={props.icon}>
        {(name) => (
          <Icon
            name={name()}
            size={13}
            color={props.active ? "#111319" : "#dce1ea"}
          />
        )}
      </If>
      <Text
        style={{
          fontSize: 12,
          fontWeight: "500",
          color: props.active ? "#111319" : "#eceef2",
        }}
      >
        {props.label}
      </Text>
    </Button>
  );
}

function StageRailButton(props: {
  icon: IconName;
  label: string;
  active?: boolean;
  activeColor?: string;
  lightCircle?: boolean;
  onPress: () => void;
}) {
  return (
    <Button
      onPress={props.onPress}
      accessibilityLabel={props.label}
      style={{ alignItems: "center", gap: 4 }}
      activeStyle={{ scale: 0.9 }}
    >
      <View
        style={{
          width: 42,
          height: 42,
          borderRadius: 21,
          alignItems: "center",
          justifyContent: "center",
          backgroundColor: props.lightCircle ? "#f4f2ec" : "#1a1d27",
          boxShadow: "0 6px 16px rgba(0,0,0,0.32)",
        }}
      >
        <Icon
          name={props.icon}
          size={18}
          color={props.active ? (props.activeColor ?? "#e3c072") : "#eceef2"}
        />
      </View>
      <Text
        style={{
          fontSize: 11,
          fontWeight: "500",
          color: "#eceef2",
          textShadow: "0 1px 4px rgba(0,0,0,0.8)",
        }}
      >
        {props.label}
      </Text>
    </Button>
  );
}

function ControlIconButton(props: {
  icon: IconName;
  label: string;
  active?: boolean;
  onPress?: () => void;
}) {
  return (
    <Button
      accessibilityLabel={props.label}
      accessibilityState={{expanded:props.onPress ? undefined : props.active}}
      tooltip={props.label}
      onPress={props.onPress}
      focusVisibleStyle={{borderWidth:1,borderColor:"#dfc080"}}
      style={{
        width: 30,
        height: 30,
        borderRadius: 8,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? "#252936" : "transparent",
      }}
      hoverStyle={{ backgroundColor: "#252936" }}
      activeStyle={{ scale: 0.92 }}
    >
      <Icon name={props.icon} size={15} color={props.active ? "#9cb2cf" : "#eceef2"} />
    </Button>
  );
}

function ControlChip(props: {
  label: string;
  actionLabel?: string;
  active?: boolean;
  gold?: boolean;
  onPress?: () => void;
}) {
  return (
    <Button
      accessibilityLabel={props.actionLabel||props.label}
      accessibilityState={{expanded:props.onPress ? undefined : props.active}}
      tooltip={props.actionLabel}
      onPress={props.onPress}
      focusVisibleStyle={{borderWidth:1,borderColor:"#dfc080"}}
      style={{
        height: 26,
        paddingHorizontal: 9,
        borderRadius: 7,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? "#303646" : "#202430",
      }}
      hoverStyle={{ backgroundColor: "#2a2f3e" }}
      activeStyle={{ scale: 0.94 }}
    >
      <Text
        style={{
          fontSize: 11,
          fontWeight: "600",
          color: props.gold ? "#dfc080" : "#eceef2",
        }}
      >
        {props.label}
      </Text>
    </Button>
  );
}
