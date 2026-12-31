# HGhub · Flutter

`hghub-flutter` 分支的 Windows 和 Android 客户端预览。仓库根目录就是 Flutter 工程，在这里执行 `flutter pub get`。Tauri 版本保留在 `main` 分支。

[客户端架构](docs/architecture/README.md) · [HPP 接入](docs/architecture/hpp-flutter.md) · [播放器选型](docs/architecture/player.md)

[开发指南](docs/DEVELOPMENT.md) · [HPP 协议](docs/plugin-protocol/README.md) · [项目声明](docs/PROJECT_POLICY.md) · [非商业许可证](LICENSE)

## Windows

在本目录执行 `flutter run -d windows --release`。运行 `flutter test` 可检查三种窗口尺寸下的导航和返回路径。

首页使用竖向胶囊导航，进入浏览页后转为侧栏。点击影片或「看更多」进入窗口播放页，Esc 返回，播放页按 F11 切换系统全屏。

窗口材质使用 Windows 11 的 DWM 系统背景。

## Android

连接设备后执行 `flutter run -d <设备编号> --release`。预览包名为 `com.hghub.flutter.preview`。

首页点击「全屏观看」进入播放页，右上角可选集。首页和分类页右上角均可搜索，进入「我的」可切换深浅色。

两个平台均使用本地静态图片和模拟数据，尚未接入 HPP 或 media_kit。
