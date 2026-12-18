import type { PlaybackChoices, PreparedMedia } from "../bridge";

export type Selection = {
  serverId?: string;
  streamIndex: number;
  resolverId?: string;
  resolverHost?: string;
  resolverStreamIndex: number;
  resolverServers: Record<string, string>;
};
export const defaultSelection = (): Selection => ({
  streamIndex: 0, resolverStreamIndex: 0, resolverServers: {},
});
export function resolvedSelection(m: PreparedMedia, previous: Selection): Selection {
  const { source, resolver, resolverRoute } = m.choices;
  const resolverServers = { ...previous.resolverServers };
  if (resolver) {
    if (resolver.serverId) resolverServers[resolver.pluginId] = resolver.serverId;
    else delete resolverServers[resolver.pluginId];
  }
  return {
    streamIndex: source.streamIndex,
    resolverStreamIndex: resolver?.streamIndex ?? 0,
    serverId: source.serverId || undefined,
    resolverId: resolverRoute?.forced ? undefined : resolver?.pluginId,
    resolverHost: resolverRoute?.host,
    resolverServers,
  };
}

export function streamName(s: PlaybackChoices["streams"][number]): string {
  return s.label || [s.height ? s.height + "P" : "", s.codec?.toUpperCase(),
    s.bitrate ? (s.bitrate / 1000000).toFixed(1) + " Mbps" : ""].filter(Boolean).join(" · ")
    || (s.kind === "external" ? "外部播放" : s.kind === "page" ? "解析流" :
       s.format === "hls" ? "HLS" : "原画") + " " + (s.index + 1);
}

export function chooseFallback(c: PreparedMedia["choices"], current: Selection, tried: Set<string>) {
  const key = (s: Selection) => JSON.stringify([s.serverId, s.streamIndex, s.resolverId, s.resolverStreamIndex]);
  tried.add(key(current));
  const alternatives: Selection[] = [];
  if (c.resolver) {
    for (const stream of c.resolver.streams) {
      if (stream.kind !== "external") alternatives.push({ ...current, resolverStreamIndex: stream.index });
    }
  }
  for (const stream of c.source.streams) {
    if (stream.index !== current.streamIndex && stream.kind !== "external") {
      alternatives.push({ ...current, streamIndex: stream.index, resolverStreamIndex: 0 });
    }
  }
  const s = alternatives.find(x => !tried.has(key(x)));
  if (s) tried.add(key(s));
  return s;
}

// The HPP transport converts SRT to WebVTT and strips privileged headers.
// Render plain text only: neither markup nor URLs from cues can execute.
export type Cue = { start: number; end: number; text: string; latest: number };
function time(value: string) {
  const m = /^(?:(\d+):)?([0-5]\d):([0-5]\d)[.,](\d{3})$/.exec(value);
  return m ? Number(m[1] || 0) * 3600 + Number(m[2]) * 60 + Number(m[3]) + Number(m[4]) / 1000 : NaN;
}
export function parseVtt(body: string) {
  const cues: Cue[] = [];
  if (body.length > 8388608) throw new Error("字幕文件超限");
  for (const block of body.replace(/^\uFEFF/, "").replace(/\r\n?/g,"\n").split(/\n[ \t]*\n+/)) {
    const lines = block.trim().split("\n");
    if (/^(NOTE|STYLE|REGION|WEBVTT)(?:\s|$)/.test(lines[0])) continue;
    const n = lines[0].includes("-->") ? 0 : 1;
    if (!lines[n]) continue;
    const pair = /^(\S+)\s+-->\s+(\S+)/.exec(lines[n]);
    if (!pair) continue;
    const start = time(pair[1]), end = time(pair[2]);
    if (!(start >= 0 && end > start && Number.isFinite(end))) continue;
    const text = lines.slice(n+1).join("\n").replace(/<[^>]{1,512}>/g,"")
      .replace(/&lt;/g,"<").replace(/&gt;/g,">").replace(/&nbsp;/g," ").replace(/&amp;/g,"&").trim();
    if (text) cues.push({ start, end, text, latest: end });
  }
  if (!cues.length) throw new Error("当前字幕轨没有可显示的内容");
  cues.sort((a,b) => a.start-b.start);
  for (let i=1; i<cues.length; i++) cues[i].latest = Math.max(cues[i].end, cues[i-1].latest);
  return cues;
}
export function captionAt(cues: Cue[], position: number) {
  let l=0,r=cues.length;
  while (l<r) {
    const m=(l+r)>>>1;
    if (cues[m].start<=position) l=m+1; else r=m;
  }
  const visible: string[] = [];
  for (let i=l-1;i>=0 && cues[i].latest>position && visible.length<4;i--)
    if (cues[i].end>position) visible.unshift(cues[i].text);
  return visible.join("\n");
}
