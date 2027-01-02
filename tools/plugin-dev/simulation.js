// Reusable local-only fixture for Flutter and HPP host smoke tests.
// The runner replaces __FIXTURE_BASE__ with its loopback HTTP server origin.
export const meta = {
  id: "fixture.simulation",
  name: "本地模拟服务",
  version: "1.0.0",
  protocol: 1,
  allowInsecureHttp: true,
};

export default function(hg) {
  const base = "__FIXTURE_BASE__";
  const user = { id: "simulation-user", name: "模拟观众" };
  const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  const sessionActive = async () => {
    const session = await hg.storage.get("session");
    if (!session) return false;
    if (session.expiresAt <= Date.now()) {
      await hg.storage.delete("session");
      return false;
    }
    return true;
  };
  const signedIn = async () => {
    if (!await sessionActive()) throw new hg.PluginError("AUTH_REQUIRED", "模拟账号未登录");
  };
  const commentRow = (id, text) => ({
    id,
    text,
    author: { id: "simulation-author", name: "模拟评论者", avatar: base + "/cover.svg" },
    likes: 0,
    liked: false,
    replyCount: 2,
  });
  return {
    auth: {
      getMethods() {
        return { methods: [{ id: "password", label: "模拟登录", form: { fields: [
          { key: "account", type: "text", label: "账号", required: true },
          { key: "password", type: "password", label: "密码", required: true },
        ] } }] };
      },
      async submit({ methodId, values }) {
        if (methodId !== "password" || values.account !== "viewer" || values.password !== "simulation") {
          throw new hg.PluginError("AUTH_INVALID", "模拟凭据不正确");
        }
        await hg.storage.set("session", { expiresAt: Date.now() + 3600000 });
        return { status: "ok", user };
      },
      async getProfile() { return await sessionActive() ? user : null; },
      async logout() { await hg.storage.delete("session"); },
    },
    search: {
      async search({ query }) {
        if (query === "slow") await wait(150);
        if (query === "fail") throw new hg.PluginError("NETWORK", "模拟搜索失败");
        if (query === "empty") return { items: [], next: null };
        return {
          items: [{ id: query || "simulation-media", title: "模拟点播", type: "movie", year: 2027 }],
          next: null,
        };
      },
      suggest({ query }) {
        return query ? [query + " 推荐"] : [];
      },
      trending() {
        return ["模拟点播", "模拟直播"];
      },
      getFilters() {
        return [{ id: "kind", label: "类型", options: [{ id: "movie", label: "电影" }] }];
      },
    },
    media: {
      async getDetail({ id }) {
        if (id === "slow") await wait(150);
        if (id === "missing") throw new hg.PluginError("NOT_FOUND", "模拟作品不存在");
        if (id === "empty") return { id, title: "空作品", playlists: [{ id: "main", episodes: [] }] };
        return { id, title: "模拟点播", playlists: [{ id: "main", episodes: [{ id: "episode-1", index: 1 }] }] };
      },
      async resolvePlayback({ mediaId }) {
        if (mediaId === "slow") await wait(150);
        if (mediaId === "fail") throw new hg.PluginError("NETWORK", "模拟播放准备失败");
        if (mediaId === "empty") return { streams: [] };
        if (mediaId === "expired") {
          return {
            streams: [{ url: base + "/clip-a.mp4", format: "progressive", serverId: "line-a" }],
            expiresAt: Date.now() - 1000,
          };
        }
        return {
          servers: [{ id: "line-a", label: "线路 A" }, { id: "line-b", label: "线路 B" }],
          streams: [
            { url: base + "/clip-a.mp4", format: "progressive", serverId: "line-a", label: "线路 A" },
            { url: base + "/clip-b.mp4", format: "progressive", serverId: "line-b", label: "线路 B" },
          ],
          subtitles: [
            { url: base + "/subtitle.vtt", format: "vtt", language: "en", label: "English", default: true },
            { url: base + "/subtitle.srt", format: "srt", language: "zh", label: "中文", headers: { "X-Subtitle-Token": "simulation" } },
          ],
        };
      },
    },
    live: {
      getGroups() { return [{ id: "group-1", label: "模拟直播" }]; },
      async listChannels({ groupId, cursor }) {
        if (groupId === "slow") await wait(150);
        if (groupId === "fail") throw new hg.PluginError("NETWORK", "模拟频道加载失败");
        if (groupId === "empty") return { items: [], next: null };
        return { items: [{ id: cursor ? "channel-2" : "channel-1", name: cursor ? "频道二" : "频道一", groupId: "group-1", number: cursor ? 2 : 1 }], next: cursor ? null : "page-2" };
      },
      getProgrammes({ channelId, from, to }) {
        return [{ channelId, title: "模拟节目", startAt: from, endAt: to }];
      },
      resolve({ channelId }) {
        if (channelId !== "channel-1" && channelId !== "channel-2") throw new hg.PluginError("NOT_FOUND", "模拟频道不存在");
        return {
          servers: [{ id: "line-a", label: "线路 A" }, { id: "line-b", label: "线路 B" }],
          streams: [
            { url: base + "/clip-a.mp4", format: "progressive", live: true, serverId: "line-a", label: "模拟信号 A" },
            { url: base + "/clip-b.mp4", format: "progressive", live: true, serverId: "line-b", label: "模拟信号 B" },
          ],
        };
      },
    },
    comments: {
      async list(args) {
        if (args.target.episodeId === "episode-unsupported") throw new hg.PluginError("UNSUPPORTED", "模拟分集不支持评论");
        if (args.target.kind === "replies") {
          return { items: [commentRow(args.cursor ? "reply-two" : "reply-one", args.cursor ? "分页回复二" : "分页回复一")], next: args.cursor ? null : "reply-next" };
        }
        return { items: [commentRow(args.cursor ? "comment-two" : "comment-one", args.cursor ? "第二条评论" : "第一条评论")], next: args.cursor ? null : "comment-next" };
      },
      async send(args) {
        await signedIn();
        if (args.text === "发送失败") throw new hg.PluginError("NETWORK", "模拟评论发送失败");
        return commentRow("comment-sent", args.text);
      },
      async like(args) {
        await signedIn();
        if (args.commentId === "reply-two") throw new hg.PluginError("UNSUPPORTED", "模拟回复点赞不支持");
      },
    },
    library: {
      async listFolders() { await signedIn(); return [{ id: "folder-1", label: "模拟目录", count: 1 }]; },
      async listMedia(args) {
        await signedIn();
        if (args.folderId === "folder-1") return { items: [{ id: "folder-media", title: "目录作品", cover: base + "/cover.svg" }], next: null };
        return { items: [{ id: args.kind + "-media", title: "模拟" + args.kind, cover: base + "/cover.svg" }], next: null };
      },
      async listFollowing(args) {
        await signedIn();
        return { items: [{ id: args.cursor ? "author-2" : "author-1", name: args.cursor ? "第二位作者" : "模拟作者", avatar: base + "/cover.svg" }], next: args.cursor ? null : "following-next" };
      },
    },
    interact: {
      async follow() { await signedIn(); },
    },
    ui: {
      getActions() { return [
        { id: "expire", label: "模拟登录过期", form: { fields: [] } },
        { id: "cancel", label: "等待中的操作", form: { fields: [] } },
      ]; },
      async submit({ actionId }) {
        if (actionId === "expire") {
          await hg.storage.set("session", { expiresAt: Date.now() - 1 });
          return { status: "ok" };
        }
        if (actionId === "cancel") {
          await wait(1500);
          return { status: "ok" };
        }
        throw new hg.PluginError("NOT_FOUND", "模拟操作不存在");
      },
    },
  };
}
