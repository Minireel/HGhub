# HGhub · Flutter

`hghub-flutter` 分支的 Windows 和 Android 客户端预览。仓库根目录就是 Flutter 工程，在这里执行 `flutter pub get`。Tauri 版本保留在 `main` 分支。

[客户端架构](docs/architecture/README.md) · [HPP 接入](docs/architecture/hpp-flutter.md) · [播放器选型](docs/architecture/player.md)

[开发指南](docs/DEVELOPMENT.md) · [HPP 协议](docs/plugin-protocol/README.md) · [项目声明](docs/PROJECT_POLICY.md) · [非商业许可证](LICENSE)

## Windows

安装 Rust MSVC 工具链后，在本目录执行 `flutter run -d windows --release`。Windows 构建会自动编译并打包 HPP 宿主。运行 `flutter test` 可检查三种窗口尺寸下的导航和返回路径。

从拼图图标进入「插件中心」，选择本地文件或输入插件、列表地址，预览并勾选要安装的项目。启用来源后，在「搜索」选择来源、输入片名，点击结果并选集播放。返回时保留搜索结果，再次打开同一集可续播。插件、设置和进度保存在 `%LOCALAPPDATA%\HGhubFlutter\hpp`。

可用 [示例插件](examples/plugin-hello.js) 试用。在插件设置中填写可访问的 HTTPS MP4 地址，然后搜索「示例」。Windows 首页、分类和个人页仍使用预览数据。

首页使用竖向胶囊导航，进入浏览页后转为侧栏。点击影片或「看更多」进入窗口播放页，Esc 返回，播放页按 F11 切换系统全屏。

窗口材质使用 Windows 11 的 DWM 系统背景。

验证本地播放时，在 PowerShell 中传入样片路径。

```powershell
flutter build windows --release
.\build\windows\x64\runner\Release\hghub.exe --sample "D:\Videos\sample.mp4"
```

首页用 media_kit 播放该文件。空格暂停或继续，左右键跳转 5 秒，M 静音。进入「看更多」并返回时保留播放位置与暂停状态。离开首页去浏览其他栏目会释放播放器。

## Android

连接设备后执行 `flutter run -d <设备编号> --release`。预览包名为 `com.hghub.flutter.preview`。

首页点击「全屏观看」进入播放页，右上角可选集。首页和分类页右上角均可搜索，进入「我的」可切换深浅色。

Android 仍使用模拟数据，尚未接入 HPP 和真实播放。
