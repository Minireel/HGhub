# Flutter 客户端开发指南

[返回项目首页](../README.md) · [客户端架构与开工顺序](architecture/README.md)

## 开始开发

在仓库根目录使用 Flutter SDK。当前预览使用 Flutter 3.47.7 和 Dart 3.13.5 开发，Windows 建议使用支持符号链接的 NTFS 目录。

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
flutter devices
```

Android 使用 `flutter run -d <设备编号>`。使用独立包名和调试签名。Gradle 使用 Flutter 指定的 NDK 构建并打包 HPP，需安装 Cargo、供 QuickJS bindgen 使用的 libclang，以及所选 ABI 对应的 Rust target。ABI 对应 `aarch64-linux-android`、`armv7-linux-androideabi` 或 `x86_64-linux-android`。单独构建 x86_64 调试包可运行 `flutter build apk --debug --target-platform android-x64`。

| 路径 | 用途 |
| --- | --- |
| `lib/main.dart`、`lib/startup.dart` | 应用入口、Windows 窗口和双端启动动画 |
| `lib/browse.dart`、`lib/player.dart` | Windows 浏览与播放预览 |
| `lib/features/hpp/`、`lib/playback/` | Windows 插件中心、搜索、详情、播放器与媒体会话 |
| `packages/hpp_flutter/` | Dart 接口、生成的绑定和 Rust 桥 |
| `lib/mobile.dart`、`lib/mobile_player.dart` | Android 导航、HPP 页面和播放器 |
| `assets/`、`branding/` | 运行时素材、图标源文件 |
| `android/`、`windows/` | 平台工程 |
| `test/` | 双端界面和交互测试 |
| `rust/hpp/`、`rust/vendor/` | HPP 核心与本地 QuickJS 补丁 |
| `tools/plugin-dev/`、`examples/` | 插件类型、假宿主、开发资料和公开示例 |

## 独立验证 HPP

Windows 使用 Rust MSVC 工具链。首次执行 `flutter build windows --release` 后，可从仓库根目录运行进程内桥接测试。测试使用临时数据目录，覆盖示例导入、启停、搜索、详情、错误、刷新、释放、持久化和取消。传入一个支持 Range 的 HTTPS MP4 地址作为脚本参数，可额外检查前 128 字节的 206 响应。

```powershell
Push-Location packages/hpp_flutter
dart pub get
dart run tool/smoke.dart
Pop-Location
```

核心可在仓库根目录独立验证，无需启动客户端。

```powershell
cargo test --locked --manifest-path rust/hpp/Cargo.toml --test public_example
cargo build --locked --manifest-path rust/hpp/Cargo.toml --example dev_host
```

[支持状态](developers/status.md)和[实现记录](plugin-protocol/IMPLEMENTATION.md)跟踪原版客户端。Flutter 的实际支持范围见[项目首页](../README.md)。

## 开发者文档站

仅构建文档时需要 Node.js 和 pnpm。工具及锁文件放在 `tools/docs/`，其中的版本号对应公开资料所记录的主线版本，Flutter 应用版本由根目录 `pubspec.yaml` 管理。

```powershell
pnpm --dir tools/docs install --frozen-lockfile
pnpm --dir tools/docs docs:build
pnpm --dir tools/docs docs:test
pnpm --dir tools/docs docs:preview
```

产物位于根目录 `dist-docs/`，详见[部署说明](developers/deployment.md)。
