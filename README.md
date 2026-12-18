# HGhub NSH · Windows x64 与 Android 源码

解压后只需保留此 `hghub-nsh/` 目录，不依赖旧 Tauri 工程。此快照包含 Windows 入口与 Android 0.1.3（build 4），应用逻辑未改。

- Windows 重建：[BUILD.md](BUILD.md)
- Android 8+ 重建：[android/README.md](android/README.md)
- `core/` 包含复用的 HPP、定制 QuickJS 和 Windows 宿主公用代码。插件协议类型在 `src/shared/`。

此包不含安装包、前端原型、签名、外部编译工具或运行库。
