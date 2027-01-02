# Flutter 与 Tauri 用户数据备份兼容性

本文用于确定首个 Flutter 版本的备份导入、导出范围，也作为 Tauri 侧实现的共同契约。备份文件采用 ZIP，内部使用稳定的清单文件描述格式版本，不直接把某个平台的原始目录当作公开格式。

本协议采用单向兼容策略。Tauri 必须能够导入 Flutter 生成的备份。Flutter 只保证自己的格式闭环，不要求读取 Tauri 的私有偏好。两端都应优先使用相同的 HPP 文件和 Flutter 格式的应用偏好，减少转换层数量。

## 当前数据结构

### HPP 宿主数据

Flutter 与 Tauri 当前使用同一套 HPP 宿主文件结构，根目录通常为应用数据目录下的 `hpp/`。

| 文件或目录 | 内容 | 首版处理 |
| --- | --- | --- |
| `index.json` | 已安装插件索引、启停状态、插件设置、线路选择、来源信息 | 导出、导入 |
| `groups.json` | 插件组、组成员、当前选中组 | 导出、导入 |
| `library.json` | 本地收藏、观看历史、分集进度、来源关联 | 导出、导入 |
| `resolver-preferences.json` | 按站点记住的解析器选择 | 导出、导入 |
| `updates.json` | 插件订阅和更新策略 | 导出、导入订阅与策略，不导出临时更新候选 |
| `<plugin-id>/plugin.js` | 已安装插件源码 | 导出、通过现有插件导入流程安装 |
| `<plugin-id>/storage.json` | 插件自有持久存储，格式和内容由插件决定 | 首版不导出 |
| `cookies.json` | 插件网络 Cookie 和网页登录会话 | 永不导出 |
| `.updates/` | 下载中的插件更新候选和校验信息 | 不导出 |

`storage.json` 虽然不是宿主 Cookie 文件，但插件可以把令牌、账号状态或其他敏感内容写入其中。首版备份不把它视为可迁移的用户数据，避免无从验证的秘密被打包。

### Flutter 应用数据

| 文件 | 内容 | 首版处理 |
| --- | --- | --- |
| `preferences.json` | 主题、颜色、启动页、卡片列数、自动播放、预加载、内容范围、首页来源、搜索来源、搜索历史、移动端来源顺序等 | 导出、导入 |
| `sources.json` | 桌面来源顺序和搜索页选择 | 导出、导入 |

Flutter 的用户偏好是单个 JSON 文件。HPP 宿主文件位于同一应用数据目录下的 `hpp/` 子目录。

### Tauri 应用数据

Tauri 的应用偏好主要保存在 WebView `localStorage`，当前包括以下用户数据：

- `hpp.preferences`
- `hpp.theme`
- `hpp.startMuted`
- `hpp.volume`
- `hpp.startPage`
- `hpp.cardColumns`
- `hpp.tabIcons`
- `hpp.searchHistory`
- `hpp.playback.servers`
- `hpp.sourceTags`
- `hpp.watchMetadata.v1`

`hpp.plugins` 只是插件列表的启动缓存，导入时由 HPP `list` 重新生成，不作为备份内容。

Tauri 的 HPP 文件与 Flutter 同构，因此两端的核心片库、插件组、插件索引和解析器偏好可以使用同一份规范化备份数据。应用偏好不能直接复制原始 `localStorage` 值，需要按字段映射成 Flutter 格式。

## 共同备份格式

ZIP 根目录必须包含 `manifest.json`。首版清单使用以下结构：

```json
{
  "format": "hghub-backup",
  "version": 1,
  "sourcePlatform": "flutter",
  "createdAt": "2027-01-02T00:00:00.000Z",
  "files": [
    "hpp/index.json",
    "app/preferences.json"
  ]
}
```

`files` 是 ZIP 中实际存在的相对路径列表，不包含绝对路径、临时目录或缓存路径。路径使用 `/` 分隔且不得包含 `..`、重复条目或符号链接。`sourcePlatform` 取 `flutter` 或 `tauri`。首版 `version` 固定为 `1`，未知版本必须拒绝导入。

两端都使用以下可迁移文件路径：

```text
manifest.json
hpp/index.json
hpp/groups.json
hpp/library.json
hpp/resolver-preferences.json
hpp/updates.json
hpp/plugins/<plugin-id>/plugin.js
app/preferences.json
app/sources.json
```

`app/preferences.json` 是 Flutter 偏好格式。Tauri 导出时必须把自己的 `localStorage` 字段映射到这个文件，不能把 WebView 原始对象直接写入。Flutter 导出时直接写出自己的 `preferences.json` 内容。`app/sources.json` 同样使用 Flutter 文件格式。

Tauri 可以额外写入下面的文件，供 Tauri 自己保留无法映射的偏好：

```text
app/tauri-local-preferences.json
```

该文件不是 Flutter 兼容范围。Flutter 导入时忽略它，Flutter 导出时不生成它。Tauri 导入 Flutter 备份时该文件不存在属于正常情况，Tauri 使用 `app/preferences.json` 和 `app/sources.json` 恢复可映射设置，其余字段使用默认值。

### Flutter 偏好字段

Flutter `app/preferences.json` 的首版字段使用现有 `preferences.json` 键名。Tauri 只需要生成能够表达这些键的 JSON，未能映射的 Tauri 偏好直接忽略：

```text
home, searchIds, mobileOrder, searchHistory,
theme, seed, colorStyle, pureBlack, start, columns,
complete, icons, autoplay, autoNext, preload, fallback, mute
```

其中 `home` 使用 Flutter 当前的 `{ "mode": string, "ids": string[] }` 结构。`searchIds`、`mobileOrder` 和 `searchHistory` 使用字符串数组。其他字段沿用 Flutter 当前 JSON 类型。

## 首版导出范围

导出 ZIP 包含以下内容，存在的文件才加入 `manifest.files`：

```text
manifest.json
hpp/index.json
hpp/groups.json
hpp/library.json
hpp/resolver-preferences.json
hpp/updates.json
hpp/plugins/<plugin-id>/plugin.js
app/preferences.json
app/sources.json
app/tauri-local-preferences.json   # 仅 Tauri 生成，Flutter 导入时忽略
```

`manifest.json` 至少记录格式版本、生成平台、生成时间和文件清单。应用不应把平台原始路径、临时文件或缓存路径写入清单。

## 明确排除

- 插件 Cookie、网页登录状态和 WebView 浏览器配置目录
- 插件 `storage.json`
- 媒体缓存、图片缓存、元数据缓存和运行日志
- `.updates/` 中未安装的更新包
- 窗口位置、窗口大小和平台专属系统设置
- `hpp.plugins` 等仅用于启动加速的缓存

导入备份不会恢复任何插件登录状态。用户导入后仍需按插件要求重新登录。

## 导入边界

1. 先校验 ZIP、清单版本、路径和每个 JSON 文件，拒绝路径穿越、重复条目和未知的必需字段。
2. 先写入临时目录并完成校验，再以原子方式替换允许迁移的文件。失败时保留原数据。
3. 插件源码写入 HPP 的安装目录结构，目录名必须经过路径和插件 ID 校验，重新打开宿主后由 HPP 重新读取和校验，不直接信任 ZIP 中的目录名。
4. 片库、进度和来源关联保留原始插件 ID。目标端没有对应插件时可以保留记录，但界面应显示来源不可用。
5. Tauri 与 Flutter 的应用偏好按白名单字段互相映射，无法映射的字段忽略，不把平台枚举值直接写入另一端。

Flutter 导入 `sourcePlatform: "tauri"` 的备份时，会把 Tauri 导出的空 `searchIds` 还原为 Flutter 的“全部来源”状态；`app/sources.json` 缺少 `order` 时按空顺序处理。这样可以兼容 Tauri 当前导出中省略或使用空数组表示默认状态的情况。

首版先保证 Flutter 导出和导入闭环。Tauri 侧必须能够读取 Flutter 备份，并在导出时生成同样的 `app/preferences.json` 与 `app/sources.json`。Flutter 不承诺导入 Tauri 私有偏好，平台差异只存在于 Tauri 的应用偏好映射层。
