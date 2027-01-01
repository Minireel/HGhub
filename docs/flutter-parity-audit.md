# HGhub Flutter 替代 Tauri 2 检查清单

更新于 2027-01-01。功能对照基于 `hghub-flutter` 的 `d144334`，三端适配和 Apple 验证更新至 `ebf199b`。对照本仓库 `main` 和 `origin/main` 的 `98f2fc1`（Tauri 2 v0.0.12）。使用 Git 对象和工作树对照，未切换分支。

## 当前进度

- **日常路径**　Windows 和 Android 都使用真实 HPP Core。插件管理、推荐、分类、搜索、详情、选集、点播、本地收藏、历史和进度已有入口。新版分类先看轮播和片单，再按需进入筛选。手机首页保留三项，分类和「我的」使用三项加搜索。插件管理移到「我的」统计下方。
- **本轮新增**　换源、下一集预加载、评论互动、详情字幕、直播、云端片库已接到共用业务代码。优先补换源和预加载的边界，按实际片源验收。不能由安装成功推断这些能力在每个来源都可用。
- **仍缺**　搜索增强、作品级云端互动、云端进度上报、本地追更、文章、外部流交接，以及 Android 网页登录等。播放器格式声明和直播实播需优先核实。
- **验证范围**　Flutter 静态分析通过，26 项自动化测试通过。新 Android x86_64 Debug APK 已覆盖安装，核对过安装包摘要，安装后未启动。桌面和移动布局另用测试宿主及本地素材渲染。用户反馈 Windows 体验不错，尚无逐功能的真机验收记录。
- **记录口径**　下文默认是源码确认。已勾选表示对应开发或测试步骤完成，设备验收另列。标为“风险”的条目来自调用链推断，尚无实机复现。P0 为替代前需排除的播放或数据风险，P1 为常用路径，P2 为增强功能，P3 为平台或协议后续项。

## 功能对照

Tauri 文件名默认相对于 `main:src/plugins/`。Flutter 页面文件名默认相对于 `lib/features/hpp/`，其他路径从仓库根算起。下表每行最后一列同时列出具体缺口、依赖和建议次序。

### 首页、分类、搜索和导航

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 首页多源播放 | `ImmersiveHome.tsx`、`HomeArrangement.tsx` 有来源和编排 | `feed.list`、`home.getSections`、`home.listSection`、`catalog.list` | 可选源、滚轮切换 | 可选源、竖滑切换 | P1。差距在分区编排、隐藏、排序及分区更多。参见 `lib/home.dart` 的 `fill` 及推荐加载，按能力选择 feed、展平首页分区或分类回退，未消费 `home.listSection`。 |
| 独立信息流 | `FeedPage.tsx` 有独立浏览 | `feed.list` 支持游标 | 首页消费 | 首页消费 | P2。已有队列、去重和游标。是否增加独立入口按内容需求决定，复用首页播放会话。 |
| 分类总览和切源 | `BrowsePages.tsx` 有分区入口和分类结果 | `catalog.getCategories/list`、`assets.prepare` | 左栏切源，轮播、横排片单、回顶 | 顶部切源菜单、轮播、横排片单、回顶 | 已接入。`workspace.dart`、`live.dart`、`catalog.dart`、`catalog_showcase.dart`。横图优先，封面回退，图片走 Core 会话。P1 回归首组为空、只有竖图、长分类树及切源释放。 |
| 分类树、筛选、排序、分页 | 父分类及直接子项、动态筛选和重试 | 分类子项、内联选项、`catalog.getFilters` | 分区标题进入网格和筛选 | 分区标题进入网格和筛选抽屉 | `catalog.dart` 的 `open/controls/quickFilters/fullGrid` 和 `media_results.dart`。父项和直接子项可选，未见任意深度的递归导航，Tauri 也只平铺一层子项。P1 验证仅子项可列举的来源、筛选后回退、异常游标。 |
| 常规搜索 | `BrowsePages.tsx` 有单源及聚合模式 | `search.search` | 选源、并发、分源展开、分页和重试 | 同左，保留独立搜索页面 | `search.dart` 的 `SourceSearch` 为每个来源维护独立 `MediaResults`，失败可按源处理。P1 补全局聚合浏览与单源筛选，保留当前分源结果。 |
| 联想、热搜、搜索筛选 | 按来源能力调用 | `search.suggest/trending/getFilters` 已校验并可调 | 无 | 无 | P1。Dart 搜索只带查询和游标，需补封装、输入防抖、过期响应丢弃、单源筛选值。分类筛选不能替代搜索筛选。 |
| 手机底栏与我的 | 原生布局按平台区分 | 宿主交互 | 保留桌面导航 | 首页三项，分类和我的为三项加搜索，浏览收缩为回顶 | `lib/mobile.dart`、`lib/mobile_dock.dart`、`lib/browse_scroll.dart`、`lib/profile.dart`。约 250 ms 收放，横滑不触发，回顶接近顶部才展开。P1 验收系统手势区、键盘和横屏。 |

### 详情、播放和媒体资源

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 作品与分集 | `PluginMediaDetail.tsx` 详情、季、播放列表、分页 | `media.getDetail/listEpisodes` | 有 | 有 | `search.dart` 的 `EpisodePicker` 使用真实列表和分集 ID、展示标签、季及后续页。P1 复核续播指向未加载页、重复集号、锁定集及无分集条目。 |
| 跨源匹配与换源 | `SourceSwitcher.tsx` 和 `LibraryPage.tsx` 有关联和确认 | `library.sources.get/link`、搜索和详情。匹配由客户端做 | 详情有候选时显示 | 同左 | `source_switch.dart`、`search.dart`。候选按已有关联、归一化标题和类型年份排序。仅在列表完整、季和集号唯一且未锁定时提示匹配，仍由用户选集并确认。优先目标进度，无记录才可选择沿用当前位置。P0 验证跨页、准备失败、取消、快速切换和关联持久化。片库卡片尚缺独立关联浏览。 |
| 线路、清晰度、解析器 | `playbackSelection.ts`、`ResolverChooser.tsx` 有选择和站点记忆 | `media.prepare` 的流、服务器、解析器选择及 `resolver.preferences.*` | 部分 | 部分 | `search.dart` 在准备失败返回 `playbackChoices` 时能选解析器和流重试。`lib/settings.dart` 能查看和清除偏好。P1 缺显式保存非空解析器偏好、当前播放主动重选和统一清晰度偏好。插件端点设置与作品播放线路分开验收。 |
| 连播和下一集预加载 | `PluginMediaDetail.tsx` 预备和接管 | `media.prepare` 的 preload 原因、`media.preload`、取消、活动及释放 | 已接，默认开启 | 已接，默认开启 | `lib/playback/local_playback.dart` 在前台、播放稳定、剩余约 60 秒且下一项为分集时触发。`lib/playback/session.dart` 仅预备相邻一集，可跨一页，切集复用，失败回普通准备。P0 补离页、禁用、过期、慢响应、非相邻手切和实时带宽竞争验证。首页下一作品不走逐集预取。 |
| 恢复和过期 | `ContentPlayer.tsx`、`PluginMediaDetail.tsx` 有刷新及选择恢复 | `media.refresh/activity/release`，资源版本及请求取消 | 刷新及可选备用流 | 同左 | `MediaSession`、`LocalPlayback`。P0 验证刷新与手动切集撞车、过期刷新后线路变化、非网络错误不重试，确认无重复会话和进度串写。 |
| 字幕 | 播放器消费 HPP 字幕 | VTT 和 SRT 转换，ASS 未支持 | 播放中详情可选、关闭 | 同左 | `subtitle_selector.dart`、`search.dart`、`lib/playback/local_playback.dart`。仅已有播放会话且有轨道时出现，直播详情复用。P1 真实字幕同步、带头资源、切流后轨道顺序变化和横屏位置待验。 |
| 媒体格式与解码 | `client.ts` 探测后注册 | `capabilities.rs` 可登记 HLS、progressive 与三类视频编码 | 探测后只声明 progressive | 同左 | P0。`workspace.dart:openPlaybackHost` 只在解码器可用时声明 progressive，不能由有播放器推断 HLS 已声明。先验证真实 HLS、加密分片、跳转和恢复，再按平台声明。 |
| 外部播放 | `ExternalPlayback.tsx` 展示确认、检查过期后调用系统 | `media.rs` 返回 `choices.external` | 无确认交接 | 无确认交接 | P2。通用准备错误已能传递 choices，Flutter 尚无消费 external 的确认、过期检查和原生交接。不把普通带凭据的媒体地址直接交给外部应用。 |

### 直播、文章、互动与片库

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 直播 | `LivePage.tsx`、`ContentPlayer.tsx` | `live.getGroups/listChannels/resolve/getProgrammes`、`live.prepare` | 分类下按源显示 | 同左 | `live.dart` 的 `SourceBrowser` 识别纯直播和混合来源，实现分组、分页、可选节目单、选线、播放。`LiveSession` 复用刷新和释放，不写点播进度。P1 真实频道、HLS、换线、返回和旋转待验。 |
| 文章和文内媒体 | `ArticlePage.tsx` 有列表、正文和文内播放 | `articles.list/getDetail`、`article.prepare`，内容校验在 `content.rs` | 无 | 无 | P2。需补 Dart 封装、安全正文渲染、图片归属和释放、文内媒体、关联作品、文章评论目标。 |
| 评论、回复、评论点赞 | `CommentsPanel.tsx` | `comments.list/send/like` | 有能力才显示 | 同左 | `search.dart` 的 `_Comments` 有作品和正在播放分集、分页、回复、发言、点赞。P1 补失效登录引导、回复不支持时的单独隐藏、内联回复、头像代理和失败回滚复核。评论点赞与作品点赞分开。 |
| 作品级云端互动 | `MediaInteractions.tsx` | `interact.like/favorite/follow` | 仅云端列表取消关注 | 同左 | P1。缺作品或分集点赞、云端收藏及目录选择、作者关注和状态回显。需先统一账号状态与失败回滚，保留本地收藏。 |
| 本地片库、历史、逐集进度 | `LibraryPage.tsx` 有筛选、批量删除、按源续播 | `library.put/get/list/history.*/progress.*` | 有 | 有 | `lib/profile.dart`、`lib/playback/session.dart`。已按源、作品、播放列表、分集保存进度。P1 补片库文本筛选、关联来源浏览，并验证不可用来源、完整模式切换、批量删除保留收藏。 |
| 云端片库、目录和关注 | `CloudLibrary.tsx` | `library.listMedia/listFolders/listFollowing` | 「我的」按能力出现 | 同左 | `lib/profile.dart` 以 `library.listMedia` 为入口条件。`cloud_library.dart` 可选源、查看收藏/点赞/历史/关注、按目录分页、导入本地收藏、取消关注和提示登录。P1 待验登录过期、目录切换、分页和不支持的子项。仅支持关注列表的插件尚无独立入口。 |
| 作品追更 | `LibraryPage.tsx` 按源每批至多 50 部 | `library.put` 的 `tracking/latestLabel` 和插件方法 `updates.check` | 无 | 无 | P1。缺详情追更、只看追更、手动检查和动态标签。与宿主 IPC 的同名插件版本检查分属两条调用链，不依赖云端片库。 |
| 云端观看进度 | `progressReporter.ts` | 插件方法 `progress.report` | 仅本地 | 仅本地 | P1。Dart 只写本地 `library.progress.set`。需按插件声明、账号状态和真实分集身份做上报、节流、离页收尾和失败隔离。 |

### 插件、系统设置与平台

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 插件安装、订阅、配置和排序 | 有 | 分发预览、应用、订阅、启停、恢复、设置和端点 | 插件中心，来源顺序落盘 | 我的 → 插件管理，顺序只保存在当前状态 | `plugin_center.dart`、`plugin_tools.dart`、`workspace.dart`、`lib/mobile.dart`。P1 补手机排序持久化，回归文件选择、多文件和相对列表授权。 |
| 插件更新调度 | `HostContext.tsx` 和 `updateClient.ts` 有启动和周期检查 | `updates.startup/tick/check/install/dismiss` | 启动、手动更新 | 手动更新 | P1。`lib/main.dart` 调 `startupUpdates`，手机 `startHost` 只读取列表，两端未封装周期 `updates.tick`。需保留冷却、前台播放延后和更新后重载。 |
| 表单、认证、网页登录 | `PluginForms.tsx` 及两端原生实现 | `form.actions/submit`、认证、可选 WebLoginProvider | 有表单，检测 WebView2 后注入 | 有表单，未注入网页登录提供者 | P1。`packages/hpp_flutter/rust/src/api.rs` 只在 Windows 注册，`android.rs` 仅初始化 JNI 上下文。Android 要补原生提供者、取消、会话隔离和回传，再验证登录持久性。 |
| 自检、日志、缓存管理 | 有日志，主线无本分支新增的三个维护命令 | 本分支增加 `plugin.selfTest/storage.usage/cache.clear` | 有入口 | 共用入口 | `plugin_tools.dart`、`lib/settings.dart`、`rust/hpp/src/maintenance.rs`。Flutter 有独立自检和本地用量/清理能力。P2 回归导出路径和活跃媒体清理边界。 |
| 网络、代理和资源 | `ProxySettings.tsx` 和媒体会话 | 系统/自定义代理、严格策略、缓存、请求头与归属、Range | 设置、探测、会话代理 | 同左 | `lib/settings.dart`、`media_results.dart`、`rust/hpp/src/network*.rs`、`media.rs`。P1 验证带头图片、Cookie、代理切换、取消后迟到响应和 64 会话上限。 |
| 设置与应用更新 | `ApplicationSettings.tsx` 比较版本及打开发布页 | 应用版本不属插件协议 | 检查 Flutter 正式发布 | 同左 | `lib/settings.dart:checkRelease` 仅比较已发布的 `flutter-x.x.x` 标签，发现新版可打开发布页。待首轮标签发布后验证。与插件更新、内容追更分离。 |
| 快捷键和原生交互 | 原客户端有桌面窗口及手机全屏适配 | 宿主职责 | Esc、F11、空格、M、F、左右快进退、首页上下键、迷你窗和置顶 | 系统返回、旋转、清屏、全屏上下滑切集 | `lib/main.dart`、`lib/home.dart`、`lib/player.dart`、`lib/mobile_player.dart`、`windows/runner/`、`android/app/src/main/`。P1 回归焦点、窗口恢复、系统栏、后台和真机手势。 |
| 其他平台 | 主线另有平台构建 | 需各平台宿主、媒体声明和登录适配 | 不代验 | 不代验 | 平台优先。`lib/main.dart` 已为五端创建真实宿主。Linux 外部初测未反馈明显功能问题，干净环境需补 VA-API Wayland 运行库。macOS 与 iOS 的构建和播放结果见下方平台验收。 |

## HPP Core 逐层核对

1. **协议与公开状态**　`docs/plugin-protocol/README.md`、`IMPLEMENTATION.md`、`docs/developers/status.md` 区分主线验收与 Flutter 补充。05、06、08、09 分别约束数据、能力、页面和传输。不能仅凭协议列名或插件声明判定端上可用。
2. **实际实现**　`rust/hpp/src/ipc.rs` 分发宿主命令，`call` 通过 `manager.rs` 调插件，`model.rs`、`content.rs` 校验内容，`library.rs` 处理本地片库，`media.rs` 和 `media/` 管理准备、刷新、代理、预取及释放。格式只以 `capabilities.rs` 接受并由前端实际登记的能力为准。
3. **原生桥**　`packages/hpp_flutter/rust/src/api.rs` 的 `Host.open/dispatch` 走通用 JSON 分发，并处理安全模式。已实现的普通 IPC 未发现因缺专用 Rust 函数而无法传递的类别。平台注入另算，Android 网页登录确实缺提供者。
4. **Dart 封装**　`packages/hpp_flutter/lib/hpp_flutter.dart` 分开封装宿主命令和插件方法。新增 `linkedSources/linkSources`、`prepareNext/preload/stopPreload`、评论、直播、云端片库接口。待补搜索元数据、文章、作品互动、追更参数、进度上报和周期更新。
5. **实际入口**　`lib/main.dart`、`lib/mobile.dart` 创建宿主并分发页面。检查插件是否启用、状态、方法、内容可见性及实际媒体返回值。示例页面、自检和模拟宿主测试均不单独算实机播放证据。

| 容易误判的层级 | 已核实例子 |
|---|---|
| Core 有，宿主未接 | Android 没有注册网页登录提供者。搜索联想等走通用 IPC，缺口在 Dart 封装和业务。 |
| 桥有，业务未使用或仅用一部分 | 旧 `Hpp.comments` 包装未被当前评论页面调用，页面走 `commentPage`。解析器偏好只读和清除。`follow` 只用于取消关注。 |
| 数据到了业务，UI 没有对应操作 | `playbackChoices` 已抵达 `EpisodePicker`，却没有外部流确认。`library.list` 能返回追更信息，片库没有追更筛选。 |
| 自检和实际消费分开看 | `maintenance.rs` 能直接探测解析器和直播准备，完成后释放。实际直播页面另走 `live.dart`。解析器参与真实准备，仍缺用户主动保存选择。 |
| 已接但参数或生命周期待补 | 只声明 progressive。预加载接管和失败回退有自动化覆盖，非相邻手切可能等待慢预备请求，需复现。字幕切流后按序号恢复需核对轨道身份。 |
| 两端均未消费或未实现 | 在已对照的常用公开 IPC 中，未确认有一整类已实现但两端均完全闲置的对外功能。不能把内部辅助函数计为产品缺口。DASH、ASS、离线下载队列尚无可用的完整 Core 路径，暂缓。 |
| Flutter 特有或更完整 | 独立插件自检、本地存储统计、按范围清理缓存，均有新增 Core 命令、Dart 包装和可见入口。 |

### 两个 Core 的源码差异

逐文件比较 `main:src-tauri/crates/hpp/src/` 的 34 个文件与 `hghub-flutter:rust/hpp/src/` 的 35 个文件。27 个同路径文件的 Git 对象一致，7 个变更，新增 1 个，主线没有单独缺失的文件。

- `ipc.rs` 增加三个维护命令，`manager.rs` 引入新增的 `maintenance.rs`。
- `media.rs`、`media/prefetch.rs`、`media/preload.rs` 增加占用统计、预取缓存清理和内部匹配器可见性。预加载实现主线已有。
- `network.rs`、`store.rs` 增加响应缓存用量与回收、过期存储统计与回收。未发现删除主线内容能力的差异。此结论限 Core 源码，平台提供者及媒体能力注册仍有差异。

## 可勾选的实施与验收顺序

### 已完成的开发与自动化步骤

- [x] 接入分类轮播、局部取色、横排片单、分区筛选、手机底栏与回顶，以及「我的」插件入口。覆盖切源、横滑、反向滚动阈值、返回位置、回顶锚点和桌面回顶，见 `test/catalog_test.dart`、`test/mobile_test.dart`。
- [x] 接入换源候选、明确选集、进度确认和关联保存。
- [x] 接入下一集预备、字节预取与复用。跨一页接管、预备失败回退由 `test/playback_session_test.dart` 覆盖。
- [x] 接入评论发送、回复、评论点赞及作品/分集目标。发送和点赞有 `test/home_test.dart` 覆盖。
- [x] 按实际能力接入字幕、直播和云端片库。真实字幕、频道和账号仍需下列验收。
- [x] 静态分析、26 项 Flutter 测试、Android x86_64 构建与覆盖安装。Windows 本轮仅记录用户体验反馈和离线组件渲染。

### 优先平台验收

- [x] Linux、macOS、iOS 工程、HPP 打包及宿主入口接入。共用解码器探测，只声明可用的 progressive，不提供网页登录。
- [x] Linux 外部初测未反馈明显功能问题。干净环境报告 `libva-wayland.so.2 => not found`。已核对锁定的 x64 和 ARM64 libmpv，两者均直接链接该库。
- [ ] 干净环境按 [README](../README.md) 补齐运行依赖后复测动态库加载和实际播放。
- [x] macOS Release 通用包。HPP 和 Mpv 均含 arm64 与 x86_64，Apple Silicon runner 上运行播放测试通过。Intel 未运行。
- [x] iOS 未签名 ARM64 Release 包。HPP 和 Mpv 架构核对通过，另在 iPhone 模拟器 Debug 包运行播放测试通过。
- [ ] Apple 真机交互、签名安装、HLS、后台恢复、硬解、文件选择及全屏或旋转仍需逐端验收。

[GitHub Actions 53149063516](https://github.com/Minireel/HGhub/actions/runs/53149063516) 对应 `ebf199b`。两个 Release 包均使用正式入口。播放测试使用独立的 `tools/apple/smoke.dart` 入口和应用共用的宿主初始化，导入公开示例，设置 Flutter butterfly HTTPS MP4，搜索并读取详情，准备本地媒体会话，等待首帧，跳转至 2 秒并检查进度超过 2.3 秒，释放播放器和会话。未自动点击正式界面。

### P0 播放稳定性

- [ ] 两个真实来源切换，验证同名不同年份、季集歧义、跨页、取消、目标已有进度和关联恢复。
- [ ] 预加载遇到手动跳集、过期、刷新、后台、关闭设置、离页及慢请求时，验证不阻塞正常播放，不残留会话。
- [ ] Windows 与 Android 分开验收真实 HLS、刷新、备用流和切线，按实测结果调整能力声明。

### P1 日常功能

- [ ] 验收直播频道、节目单、换线、旋转和退出。验收详情字幕选择、关闭、同步和切流。
- [ ] 验收评论回复、点赞回滚、头像、认证和实际分集目标，以及云端目录、授权过期、分页和导入。
- [ ] 补单源搜索筛选、联想、热搜、聚合结果与首页分区编排。
- [ ] 补片库搜索、关联浏览、追更、作品级云端互动及进度上报。
- [ ] 补 Android 网页登录、来源排序持久化、启动检查和双端插件更新调度。
- [ ] 验收代理、相对插件列表、长期浏览缓存回收、窗口焦点与系统返回。

### P2 高级能力

- [ ] P2 补解析器记忆、外部流确认、文章与文内媒体、独立信息流。
- [x] Flutter 应用更新检查与标签发布工作流已接入。
- [ ] 首次推送 `flutter-x.x.x` 后核对七个制品、签名和校验文件，验证旧版提示更新、同版不提示及下载跳转。

> 文末小计
1. **换源、预加载、播放稳定性收尾。**
2. 搜索增强、片库搜索、追更。
3. 云端互动和进度上报。
4. Android 登录、插件更新与排序。
5. 文章、首页编排、外部播放器等高级功能。