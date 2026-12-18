# 构建 Windows 便携版

这是 `hghub-nsh` 分支的独立原生入口。此源码包把 Rust broker 依赖的 HPP、定制 rquickjs-sys、登录与日志源码都收在 `core/` 内。

## 从源码 ZIP 构建

完整解压后进入 `hghub-nsh/`。整个目录可独立移动，无需父目录源码或 Git bundle；外部工具与运行库要求见下文。

## 在 Windows 上重建测试包

1. 需要 [NSH v0.10.0](https://github.com/longbridge/nsh/releases/tag/v0.10.0) Windows x64、Rust stable x64 + C/C++ 工具链、Python 3.11+。使用 NSH 发布包自带的 runtime。把 nsh 加入 PATH。NSH CLI 可自行找到类型检查器；离线时将 NSH_TSC 指向本机 TypeScript 5.9.3 可执行文件。
2. 解压上一版测试 ZIP。下例用其中的 WebView2Loader、mpv、Vulkan Loader 和相关许可；不会复制上一版的 HGhub 二进制、脚本、插件或用户数据。也可用 `--sdk`、`--mpv`、`--nsh-license` 分别指定外部依赖路径。脚本核对依赖二进制 SHA-256，版本变更时要同步审核。
3. 在本目录运行。保留旧版本，构建脚本只生成新的 ZIP。

```powershell
$env:NSH_RUNTIME = 'C:\Tools\nsh\runtime'
nsh check
nsh test App.test.tsx
nsh test tests/Motion.test.tsx
nsh test tests/Playback.test.tsx
cargo build --manifest-path broker/Cargo.toml --locked --release --target-dir .nsh\target
python scripts/package.py --broker .nsh\target\release\hghub-broker.exe --support-kit C:\Downloads\HGhub --out dist\HGhub-test.zip
python tests/verify_portable.py dist\HGhub-test.zip
```

裸 `nsh run` / `nsh package` 不会自动加入 Rust 宿主。调试原生功能请启动按上述步骤生成并解压的 HGhub.exe。包内 `nsh/assets/@hghub/hghub-broker.exe` 为启动入口在父进程所属的匿名管道上服务，无需额外启动服务、传端口或配置防火墙例外。Windows 默认 Rust 目标若选择 MSVC，要确保对应的 VC 运行库可用；静态导入检查会拦截未审核依赖。

本次产物使用 Linux x86_64 上的 NSH CLI、官方 Windows runner、Rust 1.100.1、x86_64-pc-windows-gnu 和 MinGW-w64 GCC 14。交叉构建另需 Node.js 20+、`npm ci --prefix scripts/win-resource --ignore-scripts`、`x86_64-w64-mingw32-strip` 在 PATH。把 Windows runner 放入 NSH runtime/windows，Cargo 构建加 `--target x86_64-pc-windows-gnu`，并调整 --broker 指向目标目录。打包脚本在 Linux 补入 Explorer 图标、版本、DPI 资源，核对原有可加载节地址及内容。CLI 中提示未生成 Inno Setup 安装器是预期行为。

## 验证

- 按上文指定文件运行桌面测试：界面、播放器控制、字幕及备用流。不要用无参数的 `nsh test` 混跑移动端，移动测试需要由 `mobile/test_player.py` 和 `mobile/test_screens.py` 准备独立入口和素材目录。测试不替代 Windows 真机。
- `cargo test --manifest-path broker/Cargo.toml --locked`：宿主管道与数据隔离。另见仓库 HPP 独立测试。仅 broker 启用 `native-media-paths` 提示本机媒体格式，原 JS 接口不变。
- `python tests/media_decode.py <完整路径/hghub-broker.exe>`：需要 FFmpeg（含 libx264），使用临时目录、隔离的本地测试策略和自制媒体，对比 MP4、HLS-TS、HLS-fMP4 音画、Range、字幕、刷新和回收。不访问用户片库。
- `python tests/verify_portable.py <zip>`：全新中文路径解压、CRC、图标/版本、能力白名单、x64 PE 以及导入依赖核对，不运行程序。
- Windows 必做：首次启动、实际插件文件与订阅、网页登录、MP4/HLS 首帧与拖动、换清晰度、连播、历史续播、字幕、迷你窗口、托盘和退出后无残留进程。内嵌失败时「兼容播放」须由用户主动选择。

## 锁定来源

- [NSH v0.10.0](https://github.com/longbridge/nsh/releases/tag/v0.10.0) `nsh-linux-x86_64.tar.gz` SHA-256 `e3cf02629ba3efc781f76a60a29b7a85d89c5fba700dc868f346136f987e7f01`，`nsh-windows-x86_64.zip` SHA-256 `2afa06c3d2514c062a7b02d7acec1a3ff6bdd8a3187b9dc40cc804e23681c8d2`。
- [Microsoft.Web.WebView2 1.0.3800.47](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.3800.47) x64 WebView2Loader.dll 与 webview2-com-sys 0.39.1 x64 一致。应用目录 LICENSES 保留对应声明。
- [mpv Windows 20261210](https://github.com/shinchiro/mpv-winbuild-cmake/releases/tag/20261210) x86_64 常规构建，及 LunarG VulkanRT 1.4.363.0 x64。完整下载地址、校验与所需声明见包内 `nsh/assets/@hghub/mpv/LICENSE-SOURCES.txt`。仅内部测试，公开分发前需满足完整对应源码等要求。
