# HGhub · Flutter

`hghub-flutter` 分支的 五平台客户端预览。仓库根目录就是 Flutter 工程，在这里执行 `flutter pub get`。Tauri 版本保留在 `main` 分支。

[客户端架构](docs/architecture/README.md) · [HPP 接入](docs/architecture/hpp-flutter.md) · [播放器选型](docs/architecture/player.md)

[开发指南](docs/DEVELOPMENT.md) · [HPP 协议](docs/plugin-protocol/README.md) · [项目声明](docs/PROJECT_POLICY.md) · [非商业许可证](LICENSE)

## Linux / macOS / iOS

使用 Flutter 3.47.7 和 Rust stable。在目标系统执行 `flutter pub get`。首次构建自动下载 media_kit 原生库，Cargo 按目标架构编译 HPP。

- Linux x64 或 ARM64 使用对应架构的 GNU 工具链。在 Ubuntu 安装 `clang cmake ninja-build pkg-config libgtk-3-dev libepoxy-dev build-essential libva-wayland2`，执行 `flutter build linux --release`。保留整个 bundle，运行其中的 `hghub`。可传 `--sample /绝对路径/sample.mp4` 验证本地播放，再按下方示例插件验证 HPP 播放。
- macOS 安装 Xcode、CocoaPods，执行 `rustup target add aarch64-apple-darwin x86_64-apple-darwin` 和 `flutter build macos --release`。
- iOS 在 Mac 上执行 `rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios` 和 `flutter build ios --release --no-codesign`。设备安装需另行签名。

三端数据写入应用支持目录。桌面保留系统标题栏，F11 切换全屏。迷你窗和置顶仅 Windows 提供。

### Linux 运行依赖

将 bundle 复制到另一台 Ubuntu 机器时，目标机也需要安装 `libva-wayland2`。随包的 x64 和 ARM64 `libmpv.so.2` 在加载时都依赖 `libva-wayland.so.2`，使用 X11 或软件解码也需要它。在 bundle 目录中运行以下命令，第二条没有输出表示 libmpv 没有未找到的动态库。

```sh
sudo apt install libva-wayland2
ldd ./lib/libmpv.so.2 | grep 'not found'
```

## Windows

安装 Rust MSVC 工具链后，在本目录执行 `flutter run -d windows --release`。Windows 构建会自动编译并打包 HPP 宿主。运行 `flutter test` 可检查三种窗口尺寸下的导航和返回路径。

从拼图图标进入「插件中心」，点击「添加」选择本地文件、粘贴地址或直接粘贴插件源码。可预览并勾选安装，也可将远程列表保存为订阅。拖动插件左侧手柄可在组内排序，长按插件可多选移除。

插件详情按已启用插件的实际方法显示「站点线路」「插件账号」「插件操作」。打开线路列表后，可刷新发现新线路、检测连通性或手动切换。检测不会自动改线。账号和自定义操作支持多步表单；安装 WebView2 Runtime 88 或更新版本后，提供网页登录的插件可打开独立登录窗口。插件自检可验证点播、直播和解析器调用。在「我的 → 偏好设置 → 本地数据」可查看存储占用、清理缓存。插件日志支持复制或导出，保留旧版本的插件可恢复上一版。

在「搜索」勾选来源或全选，输入片名并按回车。各来源单独翻页和重试，点击来源名展开完整网格。点击影片选集播放，返回时保留搜索结果，再次打开同一集可续播。插件、设置和进度保存在 `%LOCALAPPDATA%\HGhubFlutter\hpp`，来源排序与搜索范围保存在上一级目录的 `sources.json`。

可用 [示例插件](examples/plugin-hello.js) 试用。在插件设置中填写可访问的 HTTPS MP4 地址，然后搜索「示例」。Windows 首页从已启用片源随机混排作品，优先使用信息流，其次为首页分区、随机分类。分类页左侧列出支持分类的已启用片源，右侧按插件返回的顺序展示分类和作品。点击分类名或「全部」进入网格，可按片源提供的子分类、筛选项和排序方式浏览。

「我的」展示本地继续观看、收藏和观看历史。播放时点击星标收藏，删除历史会清除所选作品的分集进度并保留收藏。偏好设置可更改主题、卡片列数、启动页、播放行为、插件更新策略、内容范围及网络配置。首页播放片源可单选、多选或全选，独立于搜索。自动播放下一条在首页切换作品，在窗口播放页继续同一播放列表。关于页面查询主线正式发布版本。

首页使用竖向胶囊导航，进入浏览页后转为侧栏。滚轮、上下键或纵向拖动切换作品。点击「全屏观看」进入与搜索、历史共用的沉浸播放页。双击画面或按 F / F11 切换系统全屏，Esc 逐层返回。Windows 支持迷你窗口、置顶和右侧详情、选集、评论浮层。横向拖动定位，左右键跳转 5 秒。

窗口材质使用 Windows 11 的 DWM 系统背景。

验证本地播放时，在 PowerShell 中传入样片路径。

```powershell
flutter build windows --release
.\build\windows\x64\runner\Release\hghub.exe --sample "D:\Videos\sample.mp4"
```

首页用 media_kit 播放该文件。空格暂停或继续，左右键跳转 5 秒，M 静音。进入「全屏观看」并返回时保留播放位置与暂停状态。切换栏目时暂停首页播放，返回时保留位置和播放状态。

## Android

连接设备后执行 `flutter run -d <设备编号>`。预览包名为 `com.hghub.flutter.preview`，构建依赖见[开发指南](docs/DEVELOPMENT.md)。

在「插件 → 添加」导入插件，再从首页或分类页搜索。点击搜索结果选集后进入播放器，支持横屏和系统返回。API 35 x86_64 已用公开示例验证了文件导入至 MP4 播放的流程。首页推荐流和 ARM64 真机播放待验证。
