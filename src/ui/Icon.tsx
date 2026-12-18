import { Image, type ImageAsset } from "nsh";

import hghubMark from "../assets/hghub-mark.svg";

import arrowLeft from "../assets/icons/arrow-left.svg";
import check from "../assets/icons/check.svg";
import chevronDown from "../assets/icons/chevron-down.svg";
import chevronLeft from "../assets/icons/chevron-left.svg";
import chevronRight from "../assets/icons/chevron-right.svg";
import chevronUp from "../assets/icons/chevron-up.svg";
import clock from "../assets/icons/clock.svg";
import comment from "../assets/icons/comment.svg";
import download from "../assets/icons/download.svg";
import expand from "../assets/icons/expand.svg";
import eyeOff from "../assets/icons/eye-off.svg";
import folder from "../assets/icons/folder.svg";
import globe from "../assets/icons/globe.svg";
import grid from "../assets/icons/grid.svg";
import heart from "../assets/icons/heart.svg";
import heartFilled from "../assets/icons/heart-filled.svg";
import info from "../assets/icons/info.svg";
import keyboard from "../assets/icons/keyboard.svg";
import layers from "../assets/icons/layers.svg";
import moon from "../assets/icons/moon.svg";
import next from "../assets/icons/next.svg";
import pause from "../assets/icons/pause.svg";
import pip from "../assets/icons/pip.svg";
import play from "../assets/icons/play.svg";
import plugin from "../assets/icons/plugin.svg";
import plus from "../assets/icons/plus.svg";
import prev from "../assets/icons/prev.svg";
import refresh from "../assets/icons/refresh.svg";
import rss from "../assets/icons/rss.svg";
import search from "../assets/icons/search.svg";
import settings from "../assets/icons/settings.svg";
import shield from "../assets/icons/shield.svg";
import sidebar from "../assets/icons/sidebar.svg";
import sliders from "../assets/icons/sliders.svg";
import sparkles from "../assets/icons/sparkles.svg";
import star from "../assets/icons/star.svg";
import starFilled from "../assets/icons/star-filled.svg";
import sun from "../assets/icons/sun.svg";
import trash from "../assets/icons/trash.svg";
import user from "../assets/icons/user.svg";
import volume from "../assets/icons/volume.svg";
import volumeMute from "../assets/icons/volume-mute.svg";
import winClose from "../assets/icons/win-close.svg";
import winMax from "../assets/icons/win-max.svg";
import winMin from "../assets/icons/win-min.svg";
import winRestore from "../assets/icons/win-restore.svg";
import x from "../assets/icons/x.svg";
import zap from "../assets/icons/zap.svg";

const ICONS = {
  "arrow-left": arrowLeft,
  check,
  "chevron-down": chevronDown,
  "chevron-left": chevronLeft,
  "chevron-right": chevronRight,
  "chevron-up": chevronUp,
  clock,
  comment,
  download,
  expand,
  "eye-off": eyeOff,
  folder,
  globe,
  grid,
  heart,
  "heart-filled": heartFilled,
  info,
  keyboard,
  layers,
  moon,
  next,
  pause,
  pip,
  play,
  plugin,
  plus,
  prev,
  refresh,
  rss,
  search,
  settings,
  shield,
  sidebar,
  sliders,
  sparkles,
  star,
  "star-filled": starFilled,
  sun,
  trash,
  user,
  volume,
  "volume-mute": volumeMute,
  "win-close": winClose,
  "win-max": winMax,
  "win-min": winMin,
  "win-restore": winRestore,
  x,
  zap,
} as const satisfies Record<string, ImageAsset>;

export type IconName = keyof typeof ICONS;

export function Icon(props: { name: IconName; size?: number; color?: string; opacity?: number }) {
  return (
    <Image
      src={ICONS[props.name]}
      style={{
        width: props.size ?? 16,
        height: props.size ?? 16,
        tintColor: props.color,
        opacity: props.opacity ?? 1,
      }}
    />
  );
}

export function HGhubMark(props: { size?: number }) {
  return (
    <Image
      src={hghubMark}
      style={{
        width: props.size ?? 24,
        height: props.size ?? 24,
      }}
    />
  );
}
