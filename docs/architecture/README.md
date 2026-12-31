# HGhub Flutter 客户端架构

[运行与测试](../DEVELOPMENT.md) · [HPP 插件设计](hpp-flutter.md) · [播放器选型与验收](player.md)

本设计面向 Windows、Android、macOS、iOS 和 Linux。当前分支只有 Windows、Android 的交互预览和可独立运行的 Rust 核心。下文描述接入方案，实际进度见[项目首页](../../README.md)。

## 一次播放经过哪些模块

```text
Flutter 页面与手势
    │
    ├── 浏览、搜索、片库 ──────────────────┐
    └── 播放控制器 ── 准备、刷新、释放 ───┤
            │                             ▼
            │                       hpp_flutter
            │                     Dart ↔ Rust 桥
            ▼                             ▼
       media_kit                    HPP Core
       libmpv ─── 读取本地 HTTP ──► 媒体会话 ──► 来源
            │                         │
            ▼                         └── 插件运行时、网络、存储
       Flutter 视频纹理
```

- **Flutter** 持有导航、主题、手势和当前播放意图。页面根据插件公开的能力显示入口。站点规则留在第三方插件里。
- **hpp_flutter** 是应用内的 Flutter 插件，封装 Rust 宿主的启动、调用和取消。用户导入的 HPP 插件仍由 Rust 运行。
- **HPP Core** 管理插件、网络策略、资源归属、会话和片库。收藏、历史与进度通过核心读写，页面只保留展示所需的状态。
- **media_kit** 负责读流、解码、音视频同步和输出。Flutter 绘制控件，直接订阅播放器的进度、缓冲、轨道及错误事件。视频字节不经 Dart 桥中转。

## 目录与依赖方向

仓库根目录保留标准 Flutter 应用。标有「规划」的路径在对应功能接入时创建。

```text
pubspec.yaml                 应用依赖、版本、素材声明
lib/
  main.dart                  启动与依赖组装
  app/                       规划 · 主题、启动、导航、桌面与移动外壳
  features/                  规划 · home、browse、plugins、profile、player
  playback/                  规划 · 播放控制器、媒体会话交接、播放器适配
  widgets/                   规划 · 跨页面复用的视觉组件
packages/hpp_flutter/        规划 · 本地 Flutter 插件
  lib/                       Dart 公共接口，生成绑定留在 src/ 下
  rust/                      桥接 crate，按路径依赖 rust/hpp
  test/                      桥接与序列化测试
rust/
  hpp/                       独立的 hghub-hpp crate 和核心测试
  vendor/                    本地 QuickJS 补丁
android/  windows/           当前平台工程
ios/  macos/  linux/         规划 · 平台工程
assets/  branding/           运行时资源与品牌源文件
test/                        应用界面与交互测试
examples/  tools/            HPP 示例、插件开发和文档工具
docs/architecture/           Flutter 内部设计
```

现有 [main.dart](../../lib/main.dart) 用 `part` 组织预览。接入一个功能时，将该功能用到的模拟数据和私有组件从共享库中拆出，改成独立 Dart 文件和显式导入。先迁移播放控制，再接浏览与插件管理。桌面和移动视图放在同一功能目录下，共用数据与动作。当前文件位置见[开发指南](../DEVELOPMENT.md)。

应用依赖本地 `hpp_flutter` 和播放器。桥只依赖 HPP Core，核心可继续单独跑 Cargo 测试。平台窗口、系统栏、旋转和音频焦点由平台适配处理。Node 工具不参与客户端启动。

## 两个播放界面，共用一次播放

| 场景 | 预期行为 |
| --- | --- |
| 首页播放中点「全屏观看」或进入同一内容的窗口播放页 | 沿用当前会话、播放器、位置和暂停状态，只交接画面与控件 |
| 从搜索、分类或「看更多」选择其他内容 | 进入同一个独立播放页，由控制器切换内容。旧请求晚到也不能覆盖新选择 |
| Windows F11、Android 横竖屏切换 | 只改变窗口和布局，不重新解析、开流或创建第三个播放页 |
| 返回 | 恢复来源页面与滚动位置。首页接回同一内容时沿用播放。没有接收方时停止播放并释放会话 |

保留 Windows 胶囊到侧栏的过渡，以及 Android 的首页、分类、插件、我的四项导航。Android 搜索归入分类，首页右上角可直接进入。动画期间同一时刻只挂载一个活动视频输出，避免双声或重复解码。

## 建议开工顺序

1. **验证播放器**。在 Windows 和 Android 用同一组测试片验证首帧、拖动、字幕、页面交接和包体增量。此步可独立定位解码与渲染问题。
2. **打通桥接**。用公开示例完成导入、启用、列表、搜索、详情、结构化错误和取消。重启后检查插件及设置仍在。
3. **接通一次真实播放**。使用示例配置的 HTTPS MP4，经过 Rust 会话播放、拖动、保存进度、返回和续播。随后加入 HLS、换集、刷新和退出竞态测试。
4. **替换预览数据**。按能力接入首页、分类与搜索、插件管理和片库。把现有双端导航测试保留下来。
5. **逐端验收**。补齐 macOS、iOS、Linux 工程，按[同一组用例](player.md)记录每端可用能力。仅通过编译的平台继续标记为待验证。
