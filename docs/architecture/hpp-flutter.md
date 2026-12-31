# hpp_flutter 接入设计

[总体架构](README.md) · [协议总览](../plugin-protocol/README.md) · [媒体会话与传输](../plugin-protocol/09-media-transport.md)

## 插件边界

应用通过本地路径依赖 `packages/hpp_flutter`。首版采用 [flutter_rust_bridge](https://cjycode.com/flutter_rust_bridge/) 生成 Dart 与 Rust 异步绑定。它覆盖五个目标平台，适合把现有异步宿主放在应用进程内。下列设计是 Flutter 客户端内部约定，不新增 HPP 接口。

- Dart 层向应用提供有类型的插件管理、内容查询、媒体会话和片库方法。页面不拼接 IPC 动作名，不直接导入生成代码。
- Rust 桥持有长生命周期的 `Arc<PluginManager>`，复用 [ipc::dispatch](../../rust/hpp/src/ipc.rs)。首版在桥内部以 JSON 字符串传递现有 `params` 和返回值，保留字段缺省、空值及数组层级。沿用核心对插件值的处理。
- [PluginError](../../rust/hpp/src/error.rs) 保留 `code`、`message` 和可选的 `details`、`retryAfterSec`、`retryable`、`pluginId`、`playbackChoices`。桥接失败和插件返回错误分别处理，界面可据此展示重试、登录或线路选择。
- [dev_host](../../rust/hpp/examples/dev_host.rs) 仅供开发对照。正式客户端直接链接核心，不启动命令行子进程。

## 启动和关闭

1. Flutter 读取已保存的主题，按浅色白底黑字、深色黑底白字播放现有 [2 秒动画](../../lib/startup.dart)。并行初始化播放器和宿主。动画按时结束，尚未就绪的页面显示加载状态，失败时显示具体原因和重试入口。
2. 插件取得应用私有数据目录，绑定 `proxy::bind`，调用 [PluginManager::open](../../rust/hpp/src/manager.rs)。按平台接入文件读取和网页登录回调。Rust 异步运行环境与宿主同寿命，本地 HTTP 服务不能随单次调用结束。
3. 根据当前播放器与宿主共同验证过的能力执行 `host.media.configure`，再运行 `initialize_enabled`。能力属于插件加载时的快照，变化会清理旧运行时和会话，切换页面时不重复配置。
4. 应用主动关闭时取消未完成的调用和预取，停止播放器读取，释放会话，再销毁宿主。进度在播放期间和暂停时保存，避免依赖移动系统一定发出退出通知。

## Windows 插件管理

[插件详情](../../lib/features/hpp/plugin_center.dart) 按实际能力开放线路、账号和插件操作。[表单与线路面板](../../lib/features/hpp/plugin_tools.dart) 用 `form.actions` 和 `form.submit` 提交认证或自定义操作，验证码和头像使用宿主图片会话。只有用户提交认证时才允许插件发起网页登录。线路检测与切换分开，刷新时当前线路失效由核心重新选择。

[Windows 适配器](../../packages/hpp_flutter/rust/src/windows_login.rs) 探测到 WebView2 88 及以上时在初始化插件前注册。每次网页登录单独创建临时浏览环境，登录会话交给 HPP 网络层，Flutter 不接收浏览器 Cookie。

在 `packages/hpp_flutter` 目录执行 `dart run tool/plugin_tools_smoke.dart` 可用临时宿主和本机测试服务验证线路、账号、操作和日志。加 `--webview` 会打开测试登录窗口并取消，验证能力声明和取消路径，不涉及真实站点账号。

## 从示例插件到首帧

| 操作 | 已有核心入口 | 应用负责 |
| --- | --- | --- |
| 导入和启用 | `distribution.preview`、`distribution.apply`、`enable`、`list` | 展示预览并等待用户选择，放弃时调用 `distribution.discard` |
| 配置示例 | `settings.get`、`settings.set` | 在[示例插件](../../examples/plugin-hello.js)中填写自有 HTTPS MP4 的 `videoUrl` |
| 查找内容 | `call` | 依次验证 `search.search`、`media.getDetail`，保留原始作品、播放列表和分集 ID |
| 准备播放 | `media.prepare` | 传递选中的分集及线路，消费 [PreparedMedia](../../rust/hpp/src/media.rs) 的 `sessionId`、`version`、`url` 和展示信息 |
| 播放中 | `media.activity`、`library.*` | 反馈真实播放状态，按来源记录进度。续播优先使用本地进度 |
| 结束 | `media.release` | 最后一个播放界面交还会话后释放。单纯切换界面不释放 |

先留空 `videoUrl`，确认界面收到 `INVALID_ARGUMENT`，再填入有效地址验证播放。还要验证切换到另一项后，前一项迟到的成功和失败均不干扰当前界面。

## 取消、刷新与交接

- 每次可取消操作分配独立 `requestId`。离开页面或被新选择替代时调用 `cancel`。如果旧的准备请求已成功创建会话，收到结果后释放该废弃会话。
- 控制器只处理当前播放意图的事件。刷新使用 `media.refresh(sessionId, version, requestId)`，同一会话合并并发刷新。需要重载时保留当前点播位置。旧版本的事件不能覆盖新版本，也不能按相同的会话 ID 释放正在使用的新版本。
- 预取由 `media.preload` 和 `media.preload.cancel` 管理。按[第 09 章](../plugin-protocol/09-media-transport.md)区分资源预取、失效刷新和用户主动换集。取消、离线或鉴权失败不循环重试。
- 遇到 `INTERACTION_REQUIRED` 检查 `playbackChoices`。外部流经用户同意交给系统打开，解析器选择交还用户。内置播放器只打开核心准备好的本地媒体地址。

## 构建时先检查的事项

桥接 crate 从 `packages/hpp_flutter/rust` 通过 `../../../rust/hpp` 引入核心。现有 [Cargo.toml](../../rust/hpp/Cargo.toml) 的 `[patch.crates-io]` 指向本地 `rquickjs-sys`。Cargo [只采用工作区根清单的补丁](https://doc.rust-lang.org/cargo/reference/overriding-dependencies.html#the-patch-section)，因此桥独立构建时也要在其根清单指向 `../../../rust/vendor/rquickjs-sys`。用 `cargo tree -i rquickjs-sys` 核对实际路径。

Android 和 iOS 要使用目标 SDK 生成 QuickJS 绑定。Android 另验 JNI 上下文、文件选择与应用重建。每端先跑核心示例，再通过 Dart 桥复测同一示例，比较返回值、错误、取消和重启后的持久化结果。
