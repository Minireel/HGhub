import { Text, View } from "nsh";
import { Button } from "nsh/base";
import type { Drama } from "../data/model";
import { detailDramaId, favorites, toggleFavorite } from "../state/store";
import { palette } from "../theme/tokens";
import { CinemaArtwork } from "./CinemaArtwork";
import { Icon } from "./Icon";
import { motionMs } from "./Motion";

export function PosterCard(props: {
  drama: Drama;
  onPlay: () => void;
  subtitle?: string;
  progress?: number;
  showSource?: boolean;
}) {
  const isFav = () => favorites().includes(props.drama.id);

  return (
    <Button
      onPress={props.onPlay}
      style={{
        flex: 1,
        borderRadius: 20,
        borderCurve: "continuous",
        overflow: "hidden",
        backgroundColor: palette().bgSurface,
        boxShadow: palette().shadowCard,
        transitionProperty: "transform, background-color",
        transitionDuration: motionMs(180),
      }}
      hoverStyle={{
        backgroundColor: palette().bgSurfaceHover,
        scale: 1.015,
      }}
      activeStyle={{ scale: 0.985 }}
    >
      {/* Poster Visual Canvas */}
      <View
        style={{
          width: "100%",
          aspectRatio: 0.72,
          backgroundColor: "#14161e",
          overflow: "hidden",
        }}
      >
        <CinemaArtwork drama={props.drama} variant="poster" />

        {/* Top badges: Clean Matte Rating + Subtle Favorite Button */}
        <View
          style={{
            position: "absolute",
            top: 10,
            left: 10,
            right: 10,
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
          }}
        >
          <View
            style={{
              paddingHorizontal: 8,
              paddingVertical: 3,
              borderRadius: 7,
              backgroundColor: "#141720",
            }}
          >
            <Text style={{ fontSize: 11, fontWeight: "600", color: "#eceef2" }}>
              {props.drama.rating ? props.drama.rating.toFixed(1) : props.drama.pluginName.slice(0,8)}
            </Text>
          </View>

          <If when={props.drama.kind==="media"}><Button
            accessibilityLabel={isFav() ? "取消收藏" : "加入收藏"}
            onPress={() => toggleFavorite(props.drama.id)}
            style={{
              width: 28,
              height: 28,
              borderRadius: 14,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: isFav() ? "#f4f2ec" : "#161922",
            }}
            activeStyle={{ scale: 0.9 }}
          >
            <Icon
              name={isFav() ? "star-filled" : "star"}
              size={13}
              color={isFav() ? "#181b22" : "#dce1ea"}
            />
          </Button></If>
        </View>

        {/* Bottom Poster Overlay: Format + Episode Status + Optional Progress */}
        <View
          style={{
            position: "absolute",
            left: 10,
            right: 10,
            bottom: 10,
            gap: 6,
          }}
        >
          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
            <View
              style={{
                paddingHorizontal: 7,
                paddingVertical: 2,
                borderRadius: 6,
                backgroundColor: "#141720",
              }}
            >
              <Text style={{ fontSize: 10, fontWeight: "500", color: "#dce1ea" }}>
                {props.drama.format}
              </Text>
            </View>
            <Text style={{ fontSize: 10, fontWeight: "500", color: "#e4e7ee" }}>
              {[props.drama.totalEpisodes ? props.drama.totalEpisodes+" 集" : "",props.drama.status].filter(Boolean).join(" · ")}
            </Text>
          </View>

          <If when={props.progress !== undefined}>
            <View
              style={{
                height: 3,
                borderRadius: 2,
                backgroundColor: "#2e3240",
                overflow: "hidden",
              }}
            >
              <View
                style={{
                  width: `${Math.round((props.progress ?? 0) * 100)}%`,
                  height: 3,
                  borderRadius: 2,
                  backgroundColor: "#f1f3f6",
                }}
              />
            </View>
          </If>
        </View>
      </View>

      {/* Card Meta Footer */}
      <View style={{ paddingHorizontal: 12, paddingTop: 10, paddingBottom: 12, gap: 4 }}>
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 6 }}>
          <Text
            style={{ flex: 1, fontSize: 14, fontWeight: "600", color: palette().inkStrong, numberOfLines: 1 }}
          >
            {props.drama.shortTitle}
          </Text>
          <Button
            accessibilityLabel="查看详情"
            onPress={() => detailDramaId.set(props.drama.id)}
            style={{
              width: 22,
              height: 22,
              borderRadius: 11,
              alignItems: "center",
              justifyContent: "center",
            }}
            hoverStyle={{ backgroundColor: palette().bgSubtleHover }}
          >
            <Icon name="info" size={12} color={palette().inkMuted} />
          </Button>
        </View>

        <Text style={{ fontSize: 11, color: palette().inkSecondary, numberOfLines: 1 }}>
          {props.subtitle ?? props.drama.tagline}
        </Text>

        <If when={props.showSource !== false}>
          <View
            style={{
              flexDirection: "row",
              alignItems: "center",
              justifyContent: "space-between",
              marginTop: 2,
            }}
          >
            <Text style={{ fontSize: 10, color: palette().inkMuted }}>
              {props.drama.genres.slice(0, 2).join(" · ")}
            </Text>
            <Text style={{ fontSize: 10, color: palette().inkMuted }}>
              {props.drama.pluginName}
            </Text>
          </View>
        </If>
      </View>
    </Button>
  );
}
