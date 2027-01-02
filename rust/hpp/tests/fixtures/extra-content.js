// Pure-live source plus an ignored legacy namespace: no VOD namespace and no external content requests.
export const meta = { id: "fixture.extra", name: "虚构直播", version: "1.0.0", protocol: 1, allowInsecureHttp: true, defaultHeaders: { "X-Fixture-Token": "local-fixture" } };
export default function(hg) {
  const base = "__FIXTURE_BASE__";
  const remember = (method, args) => hg.storage.set("last." + method, args);
  return {
    live: {
      getGroups() { return [{ id: "group:one", label: "虚构分组" }]; },
      async listChannels(args) {
        await remember("live.listChannels", args);
        return { items: [{ id: args.cursor ? "channel:two" : "channel:one", name: args.cursor ? "虚构频道二" : "虚构频道一", logo: base + "/cover.svg", now: "本机合成画面", groupId: "group:one", number: args.cursor ? 2 : 1 }], next: args.cursor ? null : "channels:next" };
      },
      async resolve(args) {
        if (args.channelId !== "channel:one" && args.channelId !== "channel:two") throw new hg.PluginError("NOT_FOUND", "未知虚构频道");
        if (args.mediaId || args.episodeId) throw new Error("VOD identity leaked into live");
        await remember("live.resolve", args);
        return { streams: [{ url: base + "/hls/list.m3u8", format: "hls", live: true, label: "虚构直播" }, { url: base + "/clip.mp4", format: "progressive", live: true, label: "虚构备用直播" }], servers: [{ id: "signal:main", label: "虚构主信号" }, { id: "signal:backup", label: "虚构备用信号" }] };
      },
      async getProgrammes(args) {
        await remember("live.getProgrammes", args);
        return [{ title: "虚构节目单", startAt: args.from, endAt: args.from + 3600_000, description: "仅在打开时读取" }];
      },
    },
    // Legacy article declarations are deliberately ignored by HPP 1.0.
    articles: { list() { return { items: [] }; }, getDetail() { return null; } },
    ui: { getActions() { return [{ id: "inspect", label: "检查虚构参数", form: { fields: [] } }]; }, async submit() { const keys = await hg.storage.keys("last."); const result = {}; for (const key of keys) result[key] = await hg.storage.get(key); return { status: "ok", message: JSON.stringify(result) }; } },
  };
}
