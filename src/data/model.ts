import type { InstalledPlugin } from "../bridge";
import type { ArticleDetail, Category, Comment, ImageRef, MediaDetail, MediaItem, Playlist } from "../protocol";

export type PluginKind = "source" | "resolver";
export interface PluginItem {
  id: string;
  name: string;
  shortGlyph: string;
  kind: PluginKind;
  version: string;
  latestVersion?: string;
  changelog?: string;
  author: string;
  subscriptionId?: string;
  subscriptionName?: string;
  status: InstalledPlugin["status"];
  enabled: boolean;
  description: string;
  tags: string[];
  capabilities: string[];
  categories: Category[];
  entries: string[];
  raw: InstalledPlugin;
}

export interface DramaComment {
  id: string;
  author: string;
  avatarColor: string;
  content: string;
  likes: number;
  time: string;
  episodeTag?: string;
  liked?: boolean;
  replyCount?: number;
  parentId?: string;
}

export function shortTime(at?: number): string {
  if (!at) return "";
  const date = new Date(at < 1e12 ? at * 1000 : at);
  const ago = Date.now() - date.getTime();
  if (ago >= 0 && ago < 60000) return "刚刚";
  if (ago >= 0 && ago < 3600000) return Math.floor(ago / 60000) + " 分钟前";
  const two = (n: number) => String(n).padStart(2, "0");
  return date.getFullYear() + "-" + two(date.getMonth()+1) + "-" + two(date.getDate()) + " " + two(date.getHours()) + ":" + two(date.getMinutes());
}

export function commentOf(x: Comment, parentId?: string): DramaComment {
  return { id: x.id, author: x.author.name, avatarColor: "#849bb8", content: x.text,
    likes: x.likes || 0, liked: !!x.liked, time: shortTime(x.createdAt), parentId,
    replyCount: x.replyCount ?? x.replies?.length, episodeTag: parentId ? "回复" : x.region };
}

export interface Drama {
  id: string; // globally unique UI key, never sent to a plugin
  mediaId: string;
  kind: "media" | "article" | "live";
  item: MediaItem;
  title: string;
  shortTitle: string;
  tagline: string;
  format: string;
  genres: string[];
  tags: string[];
  year: number;
  region: string;
  totalEpisodes: number;
  publishedCount: number;
  status: string;
  rating: number;
  heat: string;
  heatValue: number;
  collectCount: string;
  likeCount: string;
  commentCount: number;
  director: string;
  cast: string[];
  synopsis: string;
  motif: "sword-moon" | "crimson-palace" | "neon-rain" | "golden-gourd" | "eclipse-throne" | "mist-peak" | "cyber-rift" | "vintage-lamp" | "rain-alley" | "sunlit-atelier";
  palette: { bgFrom: string; bgMid: string; bgTo: string; accent: string; glow: string; ink: string };
  pluginId: string;
  pluginName: string;
  streamTag: string;
  episodeDurationSec: number;
  playlists: Playlist[];
  methods: string[];
  related: Drama[];
  cover?: ImageRef;
  hasStreams: boolean;
  article?: ArticleDetail;
  detail?: MediaDetail;
  comments: DramaComment[];
  danmaku: string[];
  sceneLines: { text: string; speaker?: string; mood: string }[];
}

const formats = { movie: "电影", series: "剧集", anime: "动漫", variety: "综艺", documentary: "纪录片", short: "短剧", live: "直播", other: "影视" };
const count = (v?: number) => v === undefined ? "" : v >= 10000 ? (v / 10000).toFixed(1) + "万" : String(v);
export const keyOf = (pluginId: string, id: string, kind: Drama["kind"] = "media") => JSON.stringify([pluginId, kind, id]);

export function dramaOf(plugin: Pick<InstalledPlugin, "methods"> & { meta: {id:string; name:string} }, item: MediaItem, kind: Drama["kind"] = "media", detail?: MediaDetail, article?: ArticleDetail): Drama {
  const stats = item.stats || {};
  const format = kind === "article" ? "文章" : formats[item.type ?? "other"] || "影视";
  const tags = [...new Set(item.tags ?? [])];
  const lists = detail?.playlists ?? [];
  const people = detail?.people ?? [];
  const id = keyOf(plugin.meta.id, item.id, kind);
  const episodes = lists[0]?.episodes.length ?? item.episodeCount ?? item.totalEpisodes ?? 0;
  return {
    id, mediaId: item.id, item, kind, detail, article, title: item.title, shortTitle: item.title,
    tagline: [item.badge, item.year, item.author?.name, ...tags.slice(0, 3)].filter(Boolean).join(" · ") || item.description || format,
    format, genres: tags, tags, year: item.year || 0, region: "", totalEpisodes: episodes,
    publishedCount: item.totalEpisodes ?? item.episodeCount ?? episodes,
    status: item.status ? ({ ongoing:"更新中", finished:"已完结", upcoming:"待播" }[item.status] || "") : item.badge ?? "",
    rating: item.score ?? 0, heat: count(stats.hot ?? stats.plays), heatValue: stats.hot ?? stats.plays ?? 0,
    collectCount: count(stats.favorites), likeCount: count(stats.likes), commentCount: stats.comments || 0,
    director: people.filter(p => /导演|director/i.test(p.role ?? "")).map(p => p.name).join(" / "),
    cast: people.filter(p => !/导演|director/i.test(p.role ?? "")).map(p => p.name),
    synopsis: item.description || "", cover: item.cover ?? item.backdrop,
    motif: "sword-moon", palette: { bgFrom:"#15151e", bgMid:"#252331", bgTo:"#11131b", accent:"#dfc080", glow:"#be9955", ink:"#f1ece4" },
    pluginId: plugin.meta.id, pluginName: plugin.meta.name, streamTag: item.badge ?? format,
    episodeDurationSec: item.durationSec ?? 0, playlists: lists, methods: plugin.methods, hasStreams: !!article?.streams?.length,
    related: (detail?.related ?? []).filter(r => r.id !== item.id).map(r => dramaOf(plugin, r)),
    comments: [], danmaku: [], sceneLines: [],
  };
}

const entries: [string,string][] = [
  ["catalog.list", "分类目录"], ["home.getSections","推荐分区"], ["feed.list","推荐流"],
  ["live.listChannels","直播频道"], ["articles.list","专栏文章"],
];
export function pluginOf(p: InstalledPlugin, tags: string[] = []): PluginItem {
  const methods = p.methods ?? [];
  const supported = [...entries, ["search.search","搜索"], ["auth.getMethods","登录"],
    ["resolver.resolve","解析"], ["comments.list","评论"], ["media.resolvePlayback","播放"],
    ["library.listMedia","云片库"], ["ui.getActions","扩展操作"]]
    .filter(([method]) => methods.includes(method)).map(([,name]) => name);
  return {
    id: p.meta.id, name: p.meta.name, shortGlyph: Array.from(p.meta.name)[0] || "H",
    kind: p.meta.kind || "source", version: p.meta.version, author: p.meta.author || p.meta.id,
    description: p.meta.description || p.error?.message || p.meta.id, status: p.status,
    tags, enabled: p.enabled, categories: [], entries: entries.filter(([m]) => methods.includes(m)).map(([,s]) => s),
    capabilities: supported, subscriptionName:p.origin?.manifestName, subscriptionId:p.origin?.manifest, raw:p,
  };
}
