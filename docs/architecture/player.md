# 五端播放器选型与验收

[总体架构](README.md) · [HPP 接入设计](hpp-flutter.md)

## 选择

首轮采用 **Predidit/media-kit 的 `media_kit` 和 `media_kit_video`**，以 Kazumi 使用的固定提交做验证基线。五端共用 libmpv 路径，Flutter 保留现有视频上层的控件、手势、导航和动效。首轮只接一个播放后端。

| 候选 | 对 HGhub 的影响 | 决定 |
| --- | --- | --- |
| [Predidit/media-kit](https://github.com/Predidit/media-kit/tree/733f5d6b87fdec8773bd13b89225cbd54df2ccc3) | 有五端原生包清单，能追踪各架构的制品、版本与校验值。需要自行跟踪分支维护和上游修复 | 优先验证 |
| [上游 media_kit](https://pub.dev/packages/media_kit) | 同样覆盖五端，提供播放事件、轨道选择与自定义控件。发布版文档采用独立的原生依赖包 | 用作包体和兼容性对照。如果定制版没有实测收益，优先回到上游 |
| [video_player](https://pub.dev/packages/video_player) | 官方平台列表缺少 Windows 和 Linux，单独使用仍需额外桌面实现 | 不单独采用 |
| [fvp](https://pub.dev/packages/fvp) | 基于 MDK，覆盖五端，兼容 video_player 接口。需重新验证原生 SDK 的分发、字幕与轨道行为 | 仅在 libmpv 方案有阻断问题时评估 |

## 依赖与分发

按 [Kazumi 的依赖声明](https://github.com/Predidit/Kazumi/blob/main/pubspec.yaml)记录本次调研基线。两个包来自 `https://github.com/Predidit/media-kit.git`，目录分别为 `media_kit`、`media_kit_video`，共同锁定 `733f5d6b87fdec8773bd13b89225cbd54df2ccc3`。接入时提交应用锁文件。

该提交的 [Native Assets 说明](https://github.com/Predidit/media-kit/blob/733f5d6b87fdec8773bd13b89225cbd54df2ccc3/media_kit/doc/native_assets.md)要求使用同一修订，移除 `media_kit_libs_*`。构建钩子按目标下载并校验原生制品。切换到上游发布版时按对应版本说明整体调整依赖。

[原生制品清单](https://github.com/Predidit/media-kit/blob/733f5d6b87fdec8773bd13b89225cbd54df2ccc3/media_kit/hook/native_bundles.json)只说明有对应构建。本轮仅开发 Windows 和 Android。其余平台保留为设计参考。

| 平台 | 首轮目标 | 重点检查 |
| --- | --- | --- |
| Windows | x64，后续验证 ARM64 | 干净系统加载随包库，透明窗口下的纹理、缩放和 F11 |
| Android | ARM64 真机，x86_64 模拟器辅助 | 单 ABI 包体、硬解与软解、旋转、前后台、音频焦点 |
| macOS | Apple Silicon 与 Intel | 原生框架嵌入、签名、沙盒网络和窗口切换 |
| iOS | ARM64 真机 | 框架签名、本地会话访问、音频中断和恢复 |
| Linux | x64，后续验证 ARM64 | 在未预装 mpv 的干净环境检查动态库依赖、纹理输出和硬解 |

### Windows 本地样片验证（2026-12-31）

Windows 11 x64（26100），Release，基于 `7245dde`，使用上面的固定依赖。通过 [--sample](../../README.md#windows) 启动，未接入 HPP。完整目录从 40,645,154 字节增至 80,895,625 字节，增加 38.39 MiB。

- 本地无声测试图样包含 H.264 MP4（960×540，24 fps）及 HEVC、AV1 MKV（480×270，12 fps）。三种格式均有画面，暂停拖动及回退后可核对帧内时间码。两种 MKV 均显示内嵌 SRT。验证了首页进出「看更多」保留暂停与进度，以及 F11 和 Esc 切换。
- 当前样片使用软件解码和软件渲染，输出上限为 1920×1080。该版本 D3D11 路径下，暂停拖动到 14 秒、进入「看更多」再返回、回退 5 秒，曾出现进度 9 秒但画面仍为 14 秒。软件路径复测一致。恢复 GPU 路径前应复测此序列。
- 音画同步、首帧耗时、硬解与上游版对比仍待验证。

### Android HPP 首轮验证

Android API 35 x86_64 调试包使用 HPP 示例插件和 HTTPS MP4，验证了 Rust 本地媒体会话经 libmpv 解码出画、进度推进、横屏和系统返回，以及全屏上下滑切换同一播放列表中的分集。调试 APK 包含 x86_64 和 ARM64。ARM64 真机、HLS、字幕、后台恢复和硬解待单独验证。

### Windows HPP 实窗验证（2026-12-31）

同机 x64 Release，基于 `7245dde` 的工作区，含 Rust 宿主的发布目录为 92.89 MiB。使用隔离数据目录，未随应用分发社区插件。

- 社区来源返回 HLS，经过 Rust 本地代理在窗口内出画。跳转至 22:25 并暂停，返回后保留搜索结果，进度记录为 1345.689 秒。再次选中同一集，从 22:25 继续播放。
- 第二次返回后进度为 1403.731 秒。退出并重启客户端，重新搜索同一作品并选集，画面已播放到 23:25。
- 此次覆盖单个 HLS 来源。向插件声明的格式仍为 `progressive`，尚未验证多级清单、加密分片与断网恢复。

发布前逐端核对实际分发的 libmpv、FFmpeg 及其依赖的构建选项、许可证与随包声明。Dart 包许可证无法单独说明原生制品的分发条件。

## 播放链路

Flutter 只把 `PreparedMedia.url` 交给播放器。libmpv 从 Rust 监听的 `127.0.0.1` 动态端口读取。上游请求头、Cookie、重定向、Range、HLS 子资源改写和变换由核心处理。单独打开远程链接能播放，只能说明解码路径可用。

[当前能力模型](../../rust/hpp/src/capabilities.rs)可表达 `progressive`、`hls` 和 `h264`、`hevc`、`av1`。按实际播放链路报告已验证的子集。即使 libmpv 能直接打开 MPD，现有 [HPP 传输实现](../../rust/hpp/src/media.rs)也不接受 DASH。后台播放、ASS 和硬解同样要单独实测。

## 如何决定是否保留定制版

1. 同一 Flutter SDK、同一份 UI 和素材、相同 ABI 与 Release 配置，分别构建空播放器基线、上游版、定制版。保持 Rust 核心是否打包一致。Android 使用 `flutter build apk --release --split-per-abi`，对比同一 ABI 的 APK。桌面记录完整发布目录与压缩包。用接入后大小减基线得出增量。Kazumi 约 30 MB 的参考值不作为 HGhub 的测量结果或上限。
2. 用相同设备、网络和片源记录点击到首个可见视频帧的时间，区分冷启动和热切换。每组至少跑三次，记录中位数、失败次数、实际解码方式、掉帧与内存峰值。单独记录 HPP 准备耗时，便于定位瓶颈。
3. 对照下表跑完整链路。优先保证核心片源可播、会话正确和交接稳定。两版均通过时，再按包体增量、播放表现和维护成本决定。

| 用例 | 通过条件 |
| --- | --- |
| MP4、MKV，H.264、HEVC、AV1 样片 | 分别记录音画、硬解或软解结果。MP4 拖动后能继续播放，Range 正确 |
| 带头图片、Cookie 媒体、多级 HLS 和密钥 | 经会话读取成功，跨域跳转不泄露凭据，分片可连续播放 |
| 多音轨、内挂与外挂字幕 | 能切轨、关闭和恢复，拖动后同步。单独记录 ASS 表现 |
| 首页进入播放页再返回、旋转、连续切集 | 同一内容不重开流，无双声，旧帧和旧错误不覆盖新内容 |
| 地址过期、断网、取消与退出 | 刷新恢复到正确位置，失败可见，退出后释放废弃会话且无持续取流 |

每次记录提交、制品版本、设备、系统、架构、样片及结果。模拟器结果和真机结果分开记录。
