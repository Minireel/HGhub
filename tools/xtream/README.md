# Xtream Server

把 HGhub 插件宿主已经支持的频道和剧集提供给 Xtream 客户端。工具按账号独立启动 HPP 宿主。内容源、播放解析、请求头、Cookie 和媒体变换继续由宿主管理。

## 运行

需要 Python 3.10 或更新版本及仓库中的 HPP 宿主。输出 MPEG-TS 还需要 PATH 中的 FFmpeg 7.1 或更新版本。先在仓库根目录构建宿主。

```sh
cargo build --release --manifest-path src-tauri/crates/hpp/Cargo.toml --example dev_host
```

在工作树之外准备仅服务用户可读的账号文件。每个账号指定一个已取得的插件文件。相对路径以账号文件所在目录为准。将示例密码替换为随机值，并使用独立的状态目录。

```json
{
  "viewer": {
    "password": "<replace-with-a-random-secret>",
    "plugin": "source.js",
    "loop_series": true,
    "series_extension": "m3u8"
  }
}
```

```sh
python3 tools/xtream/server.py \
  --host src-tauri/crates/hpp/target/release/examples/dev_host \
  --accounts "$HOME/.config/hghub/xtream.json" \
  --state "$HOME/.local/state/hghub/xtream"
```

默认监听本机回环地址的 8080 端口。用 `--bind` 和 `--port` 更改监听范围。客户端填写服务根地址、用户名和密码。Xtream 请求会携带凭据，HLS 子资源使用临时访问令牌。服务只提供 HTTP，请限制访问范围，跨不可信网络时使用加密传输并关闭包含请求路径的访问日志。账号文件、插件和状态目录不要提交到仓库。

## 支持范围

- `player_api.php` 接受 GET 或表单 POST。支持登录、直播分类与频道、剧集分类与列表、分季详情以及按频道查询节目单。
- 直播读取插件的直播分组和频道。支持 `/live/{user}/{password}/{id}.ts` 和原生 HLS 频道的 `.m3u8`。仅有节目单能力的频道会返回节目。开启 `loop_series` 后，每部剧额外映射为一个按集循环的 TS 频道，从本次连接的第一集开始播放。
- 点播通过 `/series/{user}/{password}/{id}.{extension}` 读取主播放列表，保留真实分集 ID，跳过锁定分集。按内容源选择客户端显示的 `series_extension`，默认 `mp4`，HLS 源可设为 `m3u8`。实际响应按宿主返回的媒体格式转发。
- 首页分区和分页分类按来源顺序展示。全部列表按作品去重，分类查询保留交叉归属。首次启动按分类逐步填充，完整同步后保存快照，六小时后再次同步。保留状态目录可延续数字 ID 和上次完整目录。
- 支持原生直播、剧集、HLS 和渐进式视频。暂不提供独立电影目录、外部应用跳转或交互式登录。最多同时转封装四路 TS。音视频编码需客户端支持。

## 测试

```sh
python3 -m unittest discover -s tools/xtream
```

离线测试使用虚构内容，覆盖登录、隔离、分页、交叉分类、重启后 ID、节目单和 HLS 资源作用域。

### 跨设备 HLS 回归

在同一测试网络的两台设备或两个独立容器上运行。服务端只在回环地址提供模拟上游，对外仅提供测试用的 Xtream 入口。

```sh
# 设备 A，传入设备 B 可以访问的本机 IPv4 地址，记下打印的 URL
python3 tools/xtream/test_hls.py --serve <绑定地址>

# 设备 B，传入上一步打印的完整 URL
python3 tools/xtream/test_hls.py --check <服务端URL>
```

客户端依次请求主清单、带 Range 的二级清单和媒体分片，检查地址仍指向服务端，并比对完整分片及指定字节范围。测试使用固定样本检查 HTTP 传输，不要求播放器解码。完成后在设备 A 按 Ctrl+C 停止。
