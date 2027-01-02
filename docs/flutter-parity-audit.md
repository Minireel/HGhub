# HGhub Flutter 替代 Tauri 2 检查清单

更新于 2027-01-02，含用户 Android Release 真机反馈。功能对照基于 `hghub-flutter` 的 `d144334`，三端适配和 Apple 验证更新至 `ebf199b`。对照本仓库 `main` 和 `origin/main` 的 `98f2fc1`（Tauri 2 v0.0.12）。使用 Git 对象和工作树对照，未切换分支。

## 当前进度

- **日常路径**　Windows 和 Android 都使用真实 HPP Core。插件管理、推荐、分类、搜索、详情、选集、点播、本地收藏、历史和进度已有入口。新版分类先看轮播和片单，再按需进入筛选。手机首页保留三项，分类和「我的」使用三项加搜索。插件管理移到「我的」统计下方。
- **本轮新增**　换源、下一集预加载、评论互动、详情字幕、直播、云端片库已接到共用业务代码。用户反馈日常播放未遇到问题，换源和 HLS 基础播放正常。
- **日常功能**　作品级云端互动、云端进度上报、手机来源排序持久化、插件更新调度、解析器站点记忆和插件组已接入。片源兼容层仍待调研和实现。
- **验证范围**　Flutter 静态分析及 58 项自动化测试通过。本轮插件组相关的 48 项 Rust 集成测试、Windows Debug 编译与公开文档构建检查通过。插件组真实设备交互待验收。用户已在 Windows 和 Android x86_64 Debug 包上跑通自建站网页登录。桌面和移动布局另用测试宿主及本地素材渲染。用户确认搜索、搜索增强和手机底栏使用正常。
- **记录口径**　下文默认是源码确认。已勾选表示对应开发或测试步骤完成，设备验收另列。标为“风险”的条目来自调用链推断，尚无实机复现。P0 为替代前需排除的播放或数据风险，P1 为常用路径，P2 为增强功能，P3 为平台或协议后续项。

## 播放专项结果

Windows x64 和 Android API 35 x86_64 已完成本地模拟服务测试，详见 [P0](#p0-播放稳定性)。

## 功能对照

Tauri 文件名默认相对于 `main:src/plugins/`。Flutter 页面文件名默认相对于 `lib/features/hpp/`，其他路径从仓库根算起。下表每行最后一列同时列出具体缺口、依赖和建议次序。

### 首页、分类、搜索和导航

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 首页多源播放 | `ImmersiveHome.tsx`、`HomeArrangement.tsx` 有来源和编排 | `feed.list`、`home.getSections`、`home.listSection`、`catalog.list` | 可选源、滚轮切换 | 可选源、竖滑切换 | 保留当前首页选源和播放方式，不做分区编排、隐藏、排序或查看更多。参见 `lib/home.dart` 的 `fill` 及推荐加载，按能力选择 feed、展平首页分区或分类回退，未消费 `home.listSection`。 |
| 独立信息流 | `FeedPage.tsx` 有独立浏览 | `feed.list` 支持游标 | 首页消费 | 首页消费 | 保留首页已有的信息流队列、去重和游标，不增加独立入口。 |
| 分类总览和切源 | `BrowsePages.tsx` 有分区入口和分类结果 | `catalog.getCategories/list`、`assets.prepare` | 左栏切源，轮播、横排片单、回顶 | 顶部切源菜单、轮播、横排片单、回顶 | 已接入。`workspace.dart`、`live.dart`、`catalog.dart`、`catalog_showcase.dart`。横图优先，封面回退，图片走 Core 会话。P1 回归首组为空、只有竖图、长分类树及切源释放。 |
| 分类树、筛选、排序、分页 | 父分类及直接子项、动态筛选和重试 | 分类子项、内联选项、`catalog.getFilters` | 分区标题进入网格和筛选 | 分区标题进入网格和筛选抽屉 | `catalog.dart` 的 `open/controls/quickFilters/fullGrid` 和 `media_results.dart`。父项和直接子项可选，未见任意深度的递归导航，Tauri 也只平铺一层子项。P1 验证仅子项可列举的来源、筛选后回退、异常游标。 |
| 常规搜索 | `BrowsePages.tsx` 有单源及聚合模式 | `search.search` | 选源、并发、分源展开、分页和重试 | 同左，保留独立搜索页面 | `search.dart` 的 `SourceSearch` 为每个来源维护独立 `MediaResults`，失败可按源处理。手机采用分类页横滑片单与展开网格，Windows 布局保留。保留分源视图，不合并同名作品。 |
| 搜索历史 | `BrowsePages.tsx` 本地去重，最多 20 条 | 客户端本地功能 | 有 | 有 | 两端共用 `SourceSearch` 与本机偏好文件。提交后去重，最多 20 条，可点选复搜、删除、清空和重启恢复，与观看历史分开。 |
| 联想、热搜、搜索筛选 | 按来源能力调用 | `search.suggest/trending/getFilters` 已校验并可调 | 已接入 | 已接入 | 单源联想、单源筛选、分源热搜。筛选使用选项 ID，原游标翻页。见 `search_options.dart`。 |
| 手机底栏与我的 | 原生布局按平台区分 | 宿主交互 | 保留桌面导航 | 首页三项，分类和我的为三项加搜索，浏览收缩为回顶 | `lib/mobile.dart`、`lib/mobile_dock.dart`、`lib/browse_scroll.dart`、`lib/profile.dart`。约 250 ms 收放，横滑不触发，回顶接近顶部才展开。P1 验收系统手势区、键盘和横屏。 |

### 详情、播放和媒体资源

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 作品与分集 | `PluginMediaDetail.tsx` 详情、季、播放列表、分页 | `media.getDetail/listEpisodes` | 有 | 有 | `search.dart` 的 `EpisodePicker` 使用真实列表和分集 ID、展示标签、季及后续页。P1 复核续播指向未加载页、重复集号、锁定集及无分集条目。 |
| 跨源匹配与换源 | `SourceSwitcher.tsx` 和 `LibraryPage.tsx` 有关联和确认 | `library.sources.get/link`、搜索和详情。匹配由客户端做 | 详情有候选时显示 | 同左 | `source_switch.dart`、`search.dart`。候选按已有关联、归一化标题和类型年份排序。仅在列表完整、季和集号唯一且未锁定时提示匹配，仍由用户选集并确认。优先目标进度，无记录才可选择沿用当前位置。Android Release 真机日常换源通过。跨页、准备失败、取消和关联保存已有本地回归。 |
| 线路、清晰度、解析器 | `playbackSelection.ts`、`ResolverChooser.tsx` 有选择和站点记忆 | `media.prepare` 的流、服务器、解析器选择及 `resolver.preferences.*` | 部分 | 部分 | `search.dart` 在准备失败返回 `playbackChoices` 时能选解析器和流重试。`lib/settings.dart` 能查看和清除偏好。成功取流后可按站点记忆，默认不保存。当前播放主动重选和统一清晰度偏好仍未覆盖。插件端点设置与作品播放线路分开验收。 |
| 连播和下一集预加载 | `PluginMediaDetail.tsx` 预备和接管 | `media.prepare` 的 preload 原因、`media.preload`、取消、活动及释放 | 已接，默认开启 | 已接，默认开启 | `lib/playback/local_playback.dart` 在前台、播放稳定、剩余约 60 秒且下一项为分集时触发。`lib/playback/session.dart` 仅预备相邻一集，可跨一页，最多保留 10 分钟，预热缓存变旧时再试，准备失败按冷却最多重试三次，切集复用，失败回普通准备。离页、禁用、过期、慢响应和非相邻手切已用模拟服务复测。首页下一作品不走逐集预取。 |
| 恢复和过期 | `ContentPlayer.tsx`、`PluginMediaDetail.tsx` 有刷新及选择恢复 | `media.refresh/activity/release`，资源版本及请求取消 | 刷新及可选备用流 | 同左 | `MediaSession`、`LocalPlayback`。P0 验证刷新与手动切集撞车、过期刷新后线路变化、非网络错误不重试，确认无重复会话和进度串写。 |
| 字幕 | 播放器消费 HPP 字幕 | VTT 和 SRT 转换，ASS 未支持 | 播放中详情可选、关闭 | 同左 | `subtitle_selector.dart`、`search.dart`、`lib/playback/local_playback.dart`。仅已有播放会话且有轨道时出现，直播详情复用。P1 真实字幕同步、带头资源、切流后轨道顺序变化和横屏位置待验。 |
| 媒体格式与解码 | `client.ts` 探测后注册 | `capabilities.rs` 可登记 HLS、progressive 与三类视频编码 | 解码器可用时声明 progressive 和 hls | 同左 | `workspace.dart:openPlaybackHost`。静态 HLS 点播已在两端出画，其他平台维持原声明。 |
| 外部播放 | `ExternalPlayback.tsx` 展示确认、检查过期后调用系统 | `media.rs` 返回 `choices.external` | 无确认交接 | 无确认交接 | Flutter 不计划接入外部播放确认与跳转。 |

### 直播、文章、互动与片库

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 直播 | `LivePage.tsx`、`ContentPlayer.tsx` | `live.getGroups/listChannels/resolve/getProgrammes`、`live.prepare` | 分类下按源显示 | 同左 | `live.dart` 的 `SourceBrowser` 识别纯直播和混合来源，实现分组、分页、可选节目单、选线、播放。`LiveSession` 复用刷新和释放，不写点播进度。P1 真实频道、HLS、换线、返回和旋转待验。 |
| 文章和文内媒体 | `ArticlePage.tsx` 有列表、正文和文内播放 | 已从 Flutter HPP 移除 | 无 | 无 | 旧插件 `articles` 命名空间忽略，文章评论/互动目标与文内媒体也已移除。 |
| 评论、回复、评论点赞 | `CommentsPanel.tsx` | `comments.list/send/like` | 有能力才显示 | 同左 | `search.dart` 的 `_Comments` 有作品和正在播放分集、分页、回复、发言、点赞。P1 补失效登录引导、回复不支持时的单独隐藏、内联回复、头像代理和失败回滚复核。评论点赞与作品点赞分开。 |
| 作品级云端互动 | `MediaInteractions.tsx` | `interact.like/favorite/follow` | 详情页按能力显示 | 同左 | 作品点赞、云端收藏及可选目录、关注与取消关注。成功后更新状态，认证失效提示重新登录。本地收藏独立。 |
| 本地片库、历史、逐集进度 | `LibraryPage.tsx` 有筛选、批量删除、按源续播 | `library.put/get/list/history.*/progress.*` | 有 | 有 | `lib/profile.dart`、`lib/playback/session.dart`。已按源、作品、播放列表、分集保存进度。不做片库搜索和关联来源浏览。P1 验证不可用来源、完整模式切换、批量删除保留收藏。 |
| 云端片库、目录和关注 | `CloudLibrary.tsx` | `library.listMedia/listFolders/listFollowing` | 「我的」按能力出现 | 同左 | `lib/profile.dart` 以 `library.listMedia` 为入口条件。`cloud_library.dart` 可选源、查看收藏/点赞/历史/关注、按目录分页、导入本地收藏、取消关注和提示登录。P1 待验登录过期、目录切换、分页和不支持的子项。仅支持关注列表的插件尚无独立入口。 |
| 作品追更 | `LibraryPage.tsx` 按源每批至多 50 部 | `library.put` 的 `tracking/latestLabel` 和插件方法 `updates.check` | 无 | 无 | 不做本地追更。插件版本更新调度仍保留。 |
| 云端观看进度 | `progressReporter.ts` | `progress.report` | 按来源能力上报 | 同左 | 按作品与分集上报开始、暂停、结束和至少间隔 30 秒的心跳。离页收尾，失败不阻塞播放，认证失败停止本次会话上报。 |

### 插件、系统设置与平台

| 功能 | Tauri 2 | HPP Core | Flutter Windows | Flutter Android | 缺口、位置、优先级与依赖 |
|---|---|---|---|---|---|
| 插件安装、订阅、配置和排序 | 有 | 分发预览、应用、订阅、启停、恢复、设置和端点 | 插件中心，来源顺序落盘 | 我的 → 插件管理，顺序落盘 | `plugin_center.dart`、`plugin_tools.dart`、`workspace.dart`、`lib/mobile.dart`。后续回归文件选择、多文件和相对列表授权。 |
| 插件更新调度 | `HostContext.tsx` 和 `updateClient.ts` | `updates.startup/tick/check/install/dismiss` | 启动、手动、定时应用 | 同左 | 共用启动检查，随后每 5 秒尝试应用已下载的更新。沿用 Core 冷却、自动安装偏好和播放延后策略。发生变更时重载。 |
| 表单、认证、网页登录 | `PluginForms.tsx` 及两端原生实现 | `form.actions/submit`、认证、可选 WebLoginProvider | 有表单，检测 WebView2 后注入 | 有表单，API 28+ 且支持 `GET_COOKIE_INFO` 时注入 | 用户已在 Windows 和 Android 验证真实 HTTP 网页登录。Android 通过 JNI 桥接独立登录进程，重启后的会话恢复待验。 |
| 自检、日志、缓存管理 | 有日志，主线无本分支新增的三个维护命令 | 本分支增加 `plugin.selfTest/storage.usage/cache.clear` | 有入口 | 共用入口 | `plugin_tools.dart`、`lib/settings.dart`、`rust/hpp/src/maintenance.rs`。Flutter 有独立自检和本地用量/清理能力。P2 回归导出路径和活跃媒体清理边界。 |
| 网络、代理和资源 | `ProxySettings.tsx` 和媒体会话 | 系统/自定义代理、严格策略、缓存、请求头与归属、Range | 设置、探测、会话代理 | 同左 | `lib/settings.dart`、`media_results.dart`、`rust/hpp/src/network*.rs`、`media.rs`。P1 验证带头图片、Cookie、代理切换、取消后迟到响应和 64 会话上限。 |
| 设置与应用更新 | `ApplicationSettings.tsx` 比较版本及打开发布页 | 应用版本不属插件协议 | 按版本通道检查更新 | 同左 | `lib/settings.dart:checkRelease` 比较已发布的 `vX.Y.Z` 标签，预览版也检查 `-preview` 和 `-preview.N`，发现新版可打开发布页。待首轮标签发布后验证。与插件更新、内容追更分离。 |
| 快捷键和原生交互 | 原客户端有桌面窗口及手机全屏适配 | 宿主职责 | Esc、F11、空格、M、F、左右快进退、首页上下键、迷你窗和置顶 | 系统返回、旋转、清屏、全屏上下滑切集 | `lib/main.dart`、`lib/home.dart`、`lib/player.dart`、`lib/mobile_player.dart`、`windows/runner/`、`android/app/src/main/`。P1 回归焦点、窗口恢复、系统栏、后台和真机手势。 |
| 其他平台 | 主线另有平台构建 | 需各平台宿主、媒体声明和登录适配 | 不代验 | 不代验 | 平台优先。`lib/main.dart` 已为五端创建真实宿主。Linux 外部初测未反馈明显功能问题，干净环境需补 VA-API Wayland 运行库。macOS 与 iOS 的构建和播放结果见下方平台验收。 |

## HPP Core 逐层核对

1. **协议与公开状态**　`docs/plugin-protocol/README.md`、`IMPLEMENTATION.md`、`docs/developers/status.md` 区分主线验收与 Flutter 补充。05、06、08、09 分别约束数据、能力、页面和传输。不能仅凭协议列名或插件声明判定端上可用。
2. **实际实现**　`rust/hpp/src/ipc.rs` 分发宿主命令，`call` 通过 `manager.rs` 调插件，`model.rs`、`content.rs` 校验内容，`library.rs` 处理本地片库，`media.rs` 和 `media/` 管理准备、刷新、代理、预取及释放。格式只以 `capabilities.rs` 接受并由前端实际登记的能力为准。
3. **原生桥**　`packages/hpp_flutter/rust/src/api.rs` 的 `Host.open/dispatch` 走通用 JSON 分发，并处理安全模式。已实现的普通 IPC 未发现因缺专用 Rust 函数而无法传递的类别。Windows 和 Android 按平台能力注册网页登录提供者。
4. **Dart 封装**　`packages/hpp_flutter/lib/hpp_flutter.dart` 分开封装宿主命令和插件方法。新增 `linkedSources/linkSources`、`prepareNext/preload/stopPreload`、评论、直播、云端片库接口。已补搜索联想、热搜和筛选。已接作品互动、进度上报和插件更新调度。
5. **实际入口**　`lib/main.dart`、`lib/mobile.dart` 创建宿主并分发页面。检查插件是否启用、状态、方法、内容可见性及实际媒体返回值。示例页面、自检和模拟宿主测试均不单独算实机播放证据。

| 容易误判的层级 | 已核实例子 |
|---|---|
| 网页登录 | Windows 和 Android 均已通过真实站点登录验收。 |
| 桥有，业务未使用或仅用一部分 | 旧 `Hpp.comments` 包装未被当前评论页面调用，页面走 `commentPage`。 |
| 不纳入 Flutter 范围 | Core 返回的外部流选项和本地追更信息不要求新增界面入口。 |
| 自检和实际消费分开看 | `maintenance.rs` 能直接探测解析器和直播准备，完成后释放。实际直播页面另走 `live.dart`。解析器参与真实准备，可按站点记住用户选择。 |
| 已接但参数或生命周期待补 | 预加载接管、近过期释放、失败重试、非相邻跳集取消和回退已有自动化覆盖。字幕切流后按序号恢复需核对轨道身份。 |
| 两端均未消费或未实现 | 在已对照的常用公开 IPC 中，未确认有一整类已实现但两端均完全闲置的对外功能。不能把内部辅助函数计为产品缺口。DASH、ASS、离线下载队列尚无可用的完整 Core 路径，暂缓。 |
| Flutter 特有或更完整 | 独立插件自检、本地存储统计、按范围清理缓存，均有新增 Core 命令、Dart 包装和可见入口。 |

### 两个 Core 的源码差异

逐文件比较 `main:src-tauri/crates/hpp/src/` 的 34 个文件与 `hghub-flutter:rust/hpp/src/` 的 35 个文件。27 个同路径文件的 Git 对象一致，7 个变更，新增 1 个，主线没有单独缺失的文件。

- `ipc.rs` 增加三个维护命令，`manager.rs` 引入新增的 `maintenance.rs`。
- `media.rs`、`media/prefetch.rs`、`media/preload.rs` 增加占用统计、预取缓存清理和内部匹配器可见性。当前 Flutter Core 还将图片批次与播放会话分开限额，避免图片密集加载阻塞起播。
- `network.rs`、`store.rs` 增加响应缓存用量与回收、过期存储统计与回收。未发现删除主线内容能力的差异。此结论限 Core 源码，平台提供者及媒体能力注册仍有差异。

## 可勾选的实施与验收顺序

### 已完成的开发与自动化步骤

- [x] 接入分类轮播、局部取色、横排片单、分区筛选、手机底栏与回顶，以及「我的」插件入口。覆盖切源、横滑、反向滚动阈值、返回位置、回顶锚点和桌面回顶，见 `test/catalog_test.dart`、`test/mobile_test.dart`。
- [x] 接入换源候选、明确选集、进度确认和关联保存。
- [x] 接入下一集预备、字节预取与复用。跨一页接管、预备失败回退、近过期释放回退由 `test/playback_session_test.dart` 覆盖。
- [x] 接入评论发送、回复、评论点赞及作品/分集目标。发送和点赞有 `test/home_test.dart` 覆盖。
- [x] 按实际能力接入字幕、直播和云端片库。真实字幕、频道和账号仍需下列验收。
- [x] 静态分析及 58 项 Flutter 测试通过。此前 Android x86_64 构建与覆盖安装通过，本轮插件组完成 Windows Debug 编译，尚未设备验收。

### 后续平台验收

- [x] Linux、macOS、iOS 工程、HPP 打包及宿主入口接入。共用解码器探测，只声明可用的 progressive，不提供网页登录。
- [x] Linux 外部初测未反馈明显功能问题。干净环境报告 `libva-wayland.so.2 => not found`。已核对锁定的 x64 和 ARM64 libmpv，两者均直接链接该库。
- [ ] 干净环境按 [README](../README.md) 补齐运行依赖后复测动态库加载和实际播放。
- [x] macOS Release 通用包。HPP 和 Mpv 均含 arm64 与 x86_64，Apple Silicon runner 上运行播放测试通过。Intel 未运行。
- [x] iOS 未签名 ARM64 Release 包。HPP 和 Mpv 架构核对通过，另在 iPhone 模拟器 Debug 包运行播放测试通过。
- [ ] Apple 真机交互、签名安装、HLS、后台恢复、硬解、文件选择及全屏或旋转仍需逐端验收。

[GitHub Actions 53149063516](https://github.com/Minireel/HGhub/actions/runs/53149063516) 对应 `ebf199b`。两个 Release 包均使用正式入口。播放测试使用独立的 `tools/apple/smoke.dart` 入口和应用共用的宿主初始化，导入公开示例，设置 Flutter butterfly HTTPS MP4，搜索并读取详情，准备本地媒体会话，等待首帧，跳转至 2 秒并检查进度超过 2.3 秒，释放播放器和会话。未自动点击正式界面。

### P0 播放稳定性

- [x] Android Release 真机日常换源通过（用户实测）。
- [x] [#201 带 BOM 的 HLS 清单改写修复](https://github.com/Minireel/HGhub/pull/201) 已合入 `main`（`e1cffe1`）并同步到 Flutter（`de94dd5`）。两个分支各通过 45 项单元测试、8 项传输测试。
- [x] 本分支已同步 #194 的图片批次与播放会话分离限额，新增 70 个图片会话后仍能准备点播的传输回归。上游 PR 仍待合入，正式同步时继续复核。
- [x] Flutter 已补齐 #202 关注的下一集预备有效期、失败冷却重试、过期释放和 90 秒后再次预热，并新增近过期回退测试。上游 PR 仍待合入，设备行为继续单验。
- [x] 走查 `lib/playback/session.dart`、`local_playback.dart` 与 Core 媒体会话，补上预备会话 TTL、失败冷却重试、过期释放和图片/播放会话分开计数。自动化覆盖预备接管、失败回退、近过期回退和图片密集加载。双端模拟复测见下。
- [x] 换源专项本地回归。`test/source_switch_test.dart` 覆盖跨页、准备失败、确认取消、关闭时取消请求、目标已有进度和关联保存；`PlaybackSession` 使用目标进度生成恢复位置。
- [x] 用户确认 HLS 基础播放正常。
- [x] 预加载本地回归覆盖慢分页关闭时取消和手动跳到非相邻集数时释放预备会话，见 `test/playback_session_test.dart`。
- [x] **预加载与缓存**　Windows x64、Android API 35 x86_64 Debug 使用独立测试入口、`qa.play` 模拟插件、本地 Range 服务和真实 HPP / libmpv。验证 MP4 预热与第二集接管、关闭预加载、模拟后台生命周期回调、清缓存后跳转、离页地址失效、过期回退。各连续预热并释放 72 次，缓存归零。注入 6 秒解析延迟时，跳到第三集原先等待约 5.56 秒，修复后两端取消并返回耗时 1–2 毫秒（不含新集起播）。
- [x] **HLS 专项**　同一双端环境下，AES-128 静态 HLS 主从清单、密钥和分片预取、接管出画、跳转、到期自动刷新与续播、备用线路切换通过。通过播放控制器触发切线，未测试直播和真实弱网。

### P1 日常功能

#### 真机反馈与界面体验

- [x] **手机搜索排版**　复用分类横滑片单、海报和展开网格。360 逻辑像素宽的组件测试覆盖三列间距、单源重试、分页和返回后横滑位置。Windows 保留原排版。搜索工作区、分类及移动端共 10 项测试通过。
- [x] 用户实测手机搜索正常。
- [x] **全局骨架屏**　首页推荐、分类轮播与片单、搜索、详情与选集、评论、换源、本地与云端片库、直播频道和节目单已接入。首载无内容时显示占位，已有内容在翻页时保留。系统关闭动画时使用静态占位。播放器起播与缓冲仍转圈。
- [x] 用户反馈骨架屏没有问题。
- [x] **Android 底栏玻璃**　分类和「我的」使用 `prism_ui` 0.1.1 的 `LiquidGlassHost` 和 `LiquidGlass`，导航胶囊与右侧按钮共用背景采样。保留原有回顶动画、首页和 iOS 样式。
- [x] 用户已体验并确认手机底栏正常。
- [x] **搜索历史**　桌面和手机共用本地记录，提交非空搜索后去重，最近 20 条置前。复搜、单条删除、取消清空、确认清空与重新打开偏好文件的测试通过。
- [x] **搜索联想、热搜和筛选**　按已选来源获取热搜。仅选一个来源时支持 300 毫秒联想防抖和单选、多选筛选，切源不沿用条件。Windows 本地 HPP 宿主测试插件和 6 项组件测试通过。
- [x] 用户确认搜索增强正常，包括联想、热搜和筛选。

#### 客户端功能

- [x] Flutter 客户端接入作品级云端互动及云端观看进度上报。插件侧实测结果见下方。
- [x] Android 接入原生网页登录提供者。真实来源验收单列。
- [x] 手机来源排序持久化、启动更新检查和双端插件更新调度。

#### 真实来源验收

用户使用自建影视站和自写 HPP 插件实测。以下记录插件能力，未注明的平台和构建类型不作推断。

- [x] 表单登录
- [x] 云端片库
- [x] 云端观看进度上报
- [x] 评论
- [x] 互动
- [x] Windows WebView2 网页登录。用户已在自建 HTTP 站点跑通。
- [x] Android WebView 网页登录。用户已在 API 35 x86_64 调试包、WebView 110 上跑通自建 HTTP 站点登录。

#### 模拟服务与客户端验收

- [x] 可重复运行的模拟服务和配套测试插件已接入 `packages/hpp_flutter/tool/parity_smoke.dart` 与 `tools/plugin-dev/simulation.js`，走真实 HPP Core 和本地资源代理。已覆盖表单登录、宿主重开后的登录态、登录过期重登、取消、退出、搜索联想/热搜/筛选、空数据、慢响应、搜索和播放失败、直播分页/节目单/准备、来源切换、字幕轨、过期媒体资源和会话释放。
- [x] `parity_smoke.dart` 已验证插件错误码、延迟、过期资源返回 401、直播和点播资源请求、SRT 转 VTT、带请求头字幕、轨道顺序、评论回复/发送/点赞失败、头像资源、云端目录/分页/关注/授权过期、本地收藏导入、代理探测、插件列表、存储用量和缓存清理。
- [x] 播放器日常使用。用户反馈未遇到问题。缓存和 HLS 专项见 [P0](#p0-播放稳定性)。
- [x] 登录模拟验收。覆盖表单、登录态持久化、过期重登、取消和退出。Android 网页登录单独验收。
- [x] 直播模拟验收。覆盖频道、节目单、媒体资源请求、换线和会话释放。真实 HLS 出画、旋转和系统返回仍需设备验收。
- [x] 字幕模拟验收。覆盖 VTT、SRT 转换、带请求头资源、轨道顺序、资源选择和会话释放。播放器里的选择/关闭、跳转同步、切流恢复和横屏位置仍需设备验收。
- [x] 评论与云端片库模拟验收。覆盖回复、发送、认证失败、点赞失败路径、头像、实际分集目标、云端目录、授权过期、分页、关注和本地收藏导入。界面点赞回滚仍需单独验收。
- [x] 代理与维护命令模拟验收。覆盖代理关闭、连通性探测、相对插件列表、存储用量和缓存清理。长期浏览缓存回收、窗口焦点与系统返回仍需平台验收。

每项分别记下平台、构建类型、测试插件与实际来源的结果。模拟服务通过后，社区来源尚未覆盖的项目保留待验状态。

### 仓库协作与反馈分类

- [x] `main` 和 `hghub-flutter` 已同步 PR 模板与 README 贡献规则。标题示例供参考，按文件路径自动标注 `hpp`、`network`、`player`、`ui`、`documentation`。手动触发标注工作流，已核对 #201、#195、#196 的实际标签。
- [x] [Issue 分类入口](https://github.com/Minireel/HGhub/issues/new/choose) 已配置故障、功能建议、使用求助三类表单与对应标签。故障要求复现信息，建议要求场景、困难和期望行为，求助要求说明卡点和已尝试的方法。
- [x] 用户核对 GitHub 模板页面。未提交测试 Issue。

### P2 高级能力

- [x] 支持按站点记住解析器选择。

### HPP 协议调整

- [x] 移除文章能力，让 HGhub 专注影视。旧插件 `articles` 命名空间忽略，不改版本号；已同步宿主、类型、示例、开发资料与测试。

### 发布验收

- [x] Flutter 应用更新检查与标签发布工作流已接入。
- [ ] 首次推送 `v0.1.0-preview` 后核对七个制品、签名和校验文件，验证旧版提示更新、同版不提示及下载跳转。

### 首个版本上线前

#### 插件组

- [x] 用户可以创建「学习」「娱乐」等插件组，并为组分配插件。桌面和手机共用新建、改名、成员调整、删除和切换入口，支持共享插件与空组，当前选择持久化。
- [x] 选中一组后，只有组内启用插件生效。切换组时，首页、分类、搜索、换源和解析器选择同步更新。Core 取消离组调用并释放相关媒体、预加载和图片会话，丢弃迟到结果，保留配置、Cookie 和登录存储。两组共有插件不重启，原有手动停用状态不变。
- [x] 用真实 QuickJS 与本地 HTTP 自动验证「学习 → 娱乐 → 学习」、设置和登录保留、重开恢复、空组、共享插件、保存失败、慢搜索与解析取消、解析器路由及旧资源失效，见 rust/hpp/tests/groups.rs。4 项 Flutter 组件测试覆盖两种布局的组管理、保存错误及首页和分类刷新。

- [x] 插件组真实设备交互与真实来源往返切换验收。

公开协议、实现状态及开发测试资料已同步，文档本地构建和链接、下载包检查通过。按用户决定暂不修改 Pages 环境分支规则，Pages 未发布，待 Flutter 分支切为 main 后处理。


### 分支切换前
为tauri分支，添加数据导入导出按钮。并推送一个tauri2分支最终版本。
- [x] Flutter 分支添加数据导入导出按钮。
- [x] Flutter 备份使用 ZIP，包含插件、历史、收藏和 Flutter 格式偏好，不包含插件登录、Cookie、插件 storage 和缓存。
必须完成此任务与相关release发布，才能切换flutter版本为main分支！

数据结构与首版备份边界见[Flutter 与 Tauri 用户数据备份兼容性](flutter-tauri-backup-compatibility.md)。

### 后续值得做的

#### HPP Core 片源兼容层

- [ ] 优先调研 Kazumi 规则和 MoonTV 片源配置，分别核对格式、版本、授权范围和可复用能力，明确首批支持范围。
- [ ] 设计兼容层，映射到现有 HPP 搜索、详情、分集与播放流程。通用宿主不硬编码站点，不内置片源。列明无法映射的能力及提示方式。
- [ ] 每类格式用代表性样例验证导入、搜索、详情、选集、播放与释放，回归原生 HPP 插件。涉及协议变化时同步类型、公开文档和契约测试。
