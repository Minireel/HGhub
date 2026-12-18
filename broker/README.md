# HGhub · NSH 插件宿主

本目录是独立的 Rust 二进制，不是另一个前端。NSH 的脚本引擎和 HPP 定制的 QuickJS 不在同一个地址空间内链接。插件仍由仓库中的 `core/hpp` 解析和执行，沿用 HPP 原来的 JS 协议和资源边界。

构建、依赖、许可与免安装包组装请看 [BUILD.md](../BUILD.md)。保留仓库相对路径、Cargo.lock 与 Cargo.toml 里的 rquickjs-sys 补丁；异步归属、并发调用与取消依赖仓库内版本。

## 进程边界

- 应用使用 `src/platform/broker.ts` 启动固定资源路径的一个子进程；命令只走继承的匿名 stdin/stdout。没有控制用 TCP 端口。HPP 媒体服务仍通过受控的回环地址服务特定播放会话。
- 一行一个 UTF-8 JSON 对象。请求示例：`{"id":1,"command":"hpp_manage","args":{"action":"list","params":{}}}`。成功返回 `{id,ok:true,data}`，失败返回 `{id,ok:false,error}`。不同插件调用可乱序完成，用 id 配对；它不是 HPP 的 requestId。取消仍用原始 action 和 requestId。勿向 stdout 写日志。
- 请求帧上限 16 MiB，并发 64 个普通调用；取消不被普通调用占满。偏好请求按到达顺序原子写入。启动时先通过 `media_capabilities` 和 `host.media.configure` 注册播放器能力，再加载插件；不要每次调用都重新注册。
- 分发目录应为 `HGhub.exe`、`nsh/assets/@hghub/hghub-broker.exe`、其旁边的 Loader 和 `mpv/mpv.exe`。数据位于根目录 `HGhub.data`。一个数据目录同时只允许一个宿主；测试可给单独启动的 broker 指定绝对路径 HG_NSH_DATA_DIR，不能将扩展脚本作为启动参数。

## 复测

在仓库根目录：

```sh
cargo test --locked --manifest-path broker/Cargo.toml --test stdio
cargo test --locked --manifest-path core/hpp/Cargo.toml --features native-media-paths --lib --tests
```

测试会使用本地回环 HTTP 夹具；若启用了系统代理，测试进程的 NO_PROXY 应包含 127.0.0.1、127.0.0.2 和 localhost。Linux 跑 stdio 与 HPP 测试不等于验证过 Windows。Windows 还需实测原生文件选择、WebView2 授权、Media Foundation 和 mpv 窗口。
