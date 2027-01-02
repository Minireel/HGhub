<p align="center">
  <img src="branding/HGhub-icon.png" width="96" height="96" alt="HGhub 图标" />
</p>

<h1 align="center">HGhub · Flutter</h1>

<p align="center">
  <img src="branding/HGhub-Launch-Shotcraft.gif" alt="HGhub Launch" width="619" />
</p>

<p align="center">
  <a href="#开始使用">开始使用</a> ·
  <a href="#平台支持">平台支持</a> ·
  <a href="#hpp-core">HPP Core</a> ·
  <a href="docs/developers/index.md">插件开发</a> ·
  <a href="docs/DEVELOPMENT.md">参与开发</a> ·
  <a href="https://github.com/Minireel/HGhub/issues/new/choose">反馈问题</a>
</p>

HGhub 是一款通过 JavaScript 插件连接不同内容来源的跨平台视频播放器。在首页滑动换片，在分类里逛片单，或一次搜索多个来源。看到喜欢的作品，打开选集直接看。下次回来，从「我的」接着播。

**这里是 HGhub 当前的主力开发分支。** 我们用 Flutter 重新设计了桌面和手机上的浏览与播放体验。待关键迁移问题解决后，Flutter 版将接替 [Tauri 2 主线](https://github.com/Minireel/HGhub/tree/main)。

## 核心体验

- **边看边选。** 桌面用滚轮切换推荐，手机上下滑动换片。进入沉浸播放页，选集、看详情、读评论都不用离开画面。
- **先逛片单，再挑条件。** 分类页用轮播和横向片单展示作品。点进感兴趣的分区，再按来源提供的条件筛选和排序。
- **一次搜索，分源浏览。** 自选一个或多个来源，每个来源都能独立翻页和重试。从播放页返回时，搜索结果还在。
- **下一集提前准备。** 连播时可预加载下一集。想换个来源，先核对作品和分集，再决定是否沿用当前进度。
- **收藏和进度留在本地。** 在「我的」查看收藏、历史和继续观看。支持云端片库的来源还可以按目录浏览，将喜欢的作品导入本地。
- **按自己的习惯观看。** 切换主题、调整海报列数，自选首页来源。Windows 还支持迷你窗口和置顶，手机横屏后可上下滑动切集。
- **自己的片源，自己管理。** 订阅插件列表、检查更新、检测站点线路。遇到问题可以运行插件自检、查看日志，保留了旧版本时还可以回退。

直播、字幕、评论和云端片库按插件能力与实际内容显示。

## 开始使用

从 [Releases](https://github.com/Minireel/HGhub/releases) 下载 Flutter 预览版，或按[平台说明](#平台支持)构建运行，再添加你自己的来源。**HGhub 不内置内容源，不分发第三方插件，也不提供官方源列表。** 使用本地片库无需注册 HGhub 账号。

1. 桌面点击拼图图标打开「插件中心」，手机进入「我的 → 插件管理」。
2. 点击「添加」，选择本地文件、粘贴源码或输入插件及列表网址。确认安装并启用。
3. 从首页、分类或搜索打开作品，选择分集开始播放。

想先试一遍？导入[示例插件](examples/plugin-hello.js)，在插件设置里填入可访问的 HTTPS MP4 地址，再搜索「示例」即可。

## 平台支持

| 平台 | 当前进展 |
| --- | --- |
| Windows | 已验证实窗播放、跳转和重启续播。支持迷你窗、置顶及 WebView2 网页登录 |
| Android | API 35 x86_64 已验证插件导入、MP4 播放、旋转和滑动切集。ARM64 真机待验 |
| Linux | 外部初测未反馈明显功能问题。干净的 Ubuntu 环境需安装 `libva-wayland2`，补库后待复测 |
| macOS | Apple Silicon 与 Intel 通用包已构建，Apple Silicon 播放测试通过 |
| iOS | 未签名 ARM64 应用已构建，模拟器播放测试通过，真机待验 |

[Apple 构建与播放测试](https://github.com/Minireel/HGhub/actions/runs/53149063516) · [迁移进度与待验项目](docs/flutter-parity-audit.md)

<details>
<summary>从源码运行 · 五个平台的构建命令与依赖</summary>

使用 Flutter 3.47.7 和 Rust stable。在仓库根目录执行 `flutter pub get`。首次构建自动下载 media_kit 原生库，Cargo 按目标架构编译 HPP。

- Linux x64 或 ARM64 使用对应架构的 GNU 工具链。在 Ubuntu 安装 `clang cmake ninja-build pkg-config libgtk-3-dev libepoxy-dev build-essential libva-wayland2`，执行 `flutter build linux --release`。保留整个 bundle，运行其中的 `hghub`。可传 `--sample /绝对路径/sample.mp4` 验证本地播放，再按上方示例插件验证 HPP 播放。
- macOS 安装 Xcode、CocoaPods，执行 `rustup target add aarch64-apple-darwin x86_64-apple-darwin` 和 `flutter build macos --release`。
- iOS 在 Mac 上执行 `rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios` 和 `flutter build ios --release --no-codesign`。设备安装需另行签名。
- Windows 安装 Rust MSVC 工具链后，在本目录执行 `flutter run -d windows --release`。Windows 构建会自动编译并打包 HPP 宿主。运行 `flutter test` 可检查三种窗口尺寸下的导航和返回路径。
- Android 连接设备后执行 `flutter run -d <设备编号>`。应用 ID 为 `com.hghub.flutter`，构建依赖见[开发指南](docs/DEVELOPMENT.md)。

### Linux 运行依赖

将 bundle 复制到另一台 Ubuntu 机器时，目标机也需要安装 `libva-wayland2`。随包的 x64 和 ARM64 `libmpv.so.2` 在加载时都依赖 `libva-wayland.so.2`，使用 X11 或软件解码也需要它。在 bundle 目录中运行以下命令，第二条没有输出表示 libmpv 没有未找到的动态库。

```sh
sudo apt install libva-wayland2
ldd ./lib/libmpv.so.2 | grep 'not found'
```

### Windows 本地播放与快捷键

验证本地播放时，在 PowerShell 中传入样片路径。

```powershell
flutter build windows --release
.\build\windows\x64\runner\Release\hghub.exe --sample "D:\Videos\sample.mp4"
```

首页用 media_kit 播放该文件。空格暂停或继续，左右键跳转 5 秒，M 静音。进入「全屏观看」并返回时保留播放位置与暂停状态。切换栏目时暂停首页播放，返回时保留位置和播放状态。

Windows 的插件、设置和进度保存在 `%LOCALAPPDATA%\HGhubFlutter\hpp`，来源排序与搜索范围保存在上一级的 `sources.json`。Linux、macOS 和 iOS 使用各自的应用支持目录。

</details>

## HPP Core

[HPP Core](rust/hpp/) 是 HGhub 的 Rust 插件宿主，已与客户端框架解耦。它负责用 QuickJS 运行插件、管理网络请求和媒体会话，并保存本地片库与观看进度。客户端负责界面、交互和音视频播放。开发者可以独立构建和测试 Core，也可以用 [命令行宿主](rust/hpp/examples/dev_host.rs) 调试插件，无需启动图形界面。

| 组件 | 本分支版本 | 状态 |
| --- | --- | --- |
| [HGhub · Flutter](pubspec.yaml) | `0.1.0-preview+1` | 五平台开发预览，使用 Flutter 和 media_kit |
| [HPP Core](rust/hpp/Cargo.toml) | `0.0.1` | 独立版本的 Rust 包 `hghub-hpp`，随客户端构建 |
| [HPP 插件协议](docs/plugin-protocol/07-ecosystem.md) | `1.0.0-dev` | 1.0 开发中，插件声明 `meta.protocol: 1` |

Core 与客户端分别维护版本号。插件兼容性以 `hg.env.protocol` 和宿主实际提供的能力为准，详见[支持状态](docs/developers/status.md)。

## 文档

**[打开在线文档站 →](https://minireel.github.io/HGhub/)**

| 我想…… | 从这里开始 |
| --- | --- |
| 制作一个内容源或解析器插件 | [插件开发教程](docs/developers/index.md) |
| 了解插件文件、宿主 API 与内容模型 | [HPP 插件协议](docs/plugin-protocol/README.md) |
| 让 Agent 协助开发插件 | [Agent 开发指南](docs/developers/agent.md) |
| 修改客户端或自行构建 | [客户端开发指南](docs/DEVELOPMENT.md) |
| 查看插件支持范围 | [支持状态](docs/developers/status.md) |

## 参与、交流、贡献

反馈前请先[搜索已有讨论](https://github.com/Minireel/HGhub/issues?q=is%3Aissue)。[新建 Issue](https://github.com/Minireel/HGhub/issues/new/choose) 时选择故障反馈、功能建议或使用求助，每条聚焦一个问题。提建议时，请说明使用场景、遇到的困难和期望的效果。

提交 [Pull Request](https://github.com/Minireel/HGhub/pulls) 时，Tauri 2 选 `main`，Flutter 选 `hghub-flutter`。标题建议写成 `fix(player): 修复切集后画面停留在上一集的问题`。按 [PR 模板](.github/pull_request_template.md) 说明改动和验证结果，GitHub 会根据[文件路径](.github/labeler.yml)自动添加模块标签。

社区交流 · [Linux.DO](https://linux.do/)

## 许可证与非商业立场

本项目源码公开，采用 [PolyForm Noncommercial 1.0.0](LICENSE)。**禁止商业用途**，包括销售、广告变现、卡密、VIP、付费解锁，以及作为收费产品或服务的一部分使用；具体以许可证全文为准。

维护者**不提供商业授权，不接受广告、推广或商务合作**，也未授权任何人以本项目名义收费。社区技术贡献与问题反馈不属于商务合作。

项目不运营内容托管服务，与外部内容提供者无官方隶属或背书关系。完整责任边界、维护政策与权益反馈说明见[项目声明](docs/PROJECT_POLICY.md)。
