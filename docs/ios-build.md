# iOS 构建与安装指南

[返回项目首页](../README.md)

本文说明如何为 HGhub 构建未签名 Release IPA、完成自签安装，以及 iOS 端已知问题与插件导入经验。

## 背景

上游 `Minireel/HGhub` 源码已经原生具备完整的 iOS 适配能力：

- `src-tauri/Cargo.toml`：`[lib]` 的 `crate-type` 已包含 `staticlib`、`cdylib`、`rlib`，并在 `[target.'cfg(target_os = "ios")'.dependencies]` 中配置了 `objc2`。
- `src-tauri/crates/hpp/Cargo.toml`：`reqwest` 使用纯 Rust `rustls-tls`；`rquickjs` 对 `ios` 开启 `bindgen`，并通过 `[patch.crates-io]` 使用本地 `vendor/rquickjs-sys`。
- `src-tauri/src/lib.rs`：已使用 `#[cfg_attr(mobile, tauri::mobile_entry_point)]` 标记移动端入口，桌面端与 Android 独占逻辑均已通过 `#[cfg(...)]` 隔离。
- `src-tauri/src/commands.rs`：已通过 `objc2` 调用 UIKit 实现横竖屏切换以及状态栏 / Home 指示条隐藏。
- `src-tauri/icons/ios/`：已自带 18 张 AppIcon 图标资源。
- `scripts/build-ios-unsigned.sh`：仓库已自带无签名 Release 构建脚本（绕开 Tauri 2.10.1 缺少 `ios build --no-sign` 的限制）。

此前仓库仅有挂在 `v*` tag 发布流中的多平台 `release.yml`，缺少可按需单独触发的 iOS 无签名构建 workflow 与完整说明文档。本 PR 新增 `.github/workflows/build-ios.yml` 与本文档以补齐该能力。

> **关于占位 Team ID**：`.github/workflows/build-ios.yml` 中的 `APPLE_DEVELOPMENT_TEAM: "ABCDE12345"`（以及 `src-tauri/tauri.conf.json` 中 `bundle.iOS.developmentTeam` 的相同取值）仅用于无签名 CI 构建占位。如需使用自己的 Apple 开发者证书进行正式签名，将其替换为你的真实 Team ID 即可。

## 构建方法

### 方式一：GitHub Actions 手动构建（推荐）

1. 打开仓库的 **Actions** 页面。
2. 在左侧工作流列表中选择 **Build iOS (Unsigned IPA)**。
3. 点击 **Run workflow**，按需填写输入参数：
   - `bundle_id`（可选）：iOS Bundle Identifier，默认 `com.hghub.player`。
4. 等待运行完成后，在运行详情页下载 Artifact **`HGhub-iOS-unsigned-ipa`**（默认保留 14 天，内含 `HGhub-iOS-unsigned.ipa`）。

流水线关键步骤：

| 步骤 | 说明 |
| --- | --- |
| 运行环境 | `macos-latest`，`pnpm 10`，`Node.js 22` |
| Rust 工具链 | `dtolnay/rust-toolchain@stable`，目标 `aarch64-apple-ios`、`aarch64-apple-ios-sim`，并启用 `swatinem/rust-cache@v2` |
| 初始化工程 | `pnpm install --frozen-lockfile` 后执行 `pnpm tauri ios init --ci`（若 `src-tauri/icons/ios` 存在则直接复用） |
| 修补 `Info.plist` | 使用 `/usr/libexec/PlistBuddy` 为所有 `Info.plist` 补齐 `UISupportedInterfaceOrientations`（含 `~iphone` / `~ipad` 变体，支持竖屏及左右横屏）与 `NSAppTransportSecurity.NSAllowsArbitraryLoads = true` |
| 无签名构建 | 执行 `bash scripts/build-ios-unsigned.sh <版本号>` 产出未签名 Release IPA |
| 产物校验与上传 | 打印 SHA-256 与包内元数据，校验 IPA 中 `_CodeSignature` 与 `embedded.mobileprovision` 数量为 `0` 后上传 Artifact |

> 该工作流已在 fork/测试仓库实测全绿（约 3 分 14 秒产出未签名 IPA）。

### 方式二：本地 macOS 构建

基础环境：Xcode（含 iOS SDK）、Node.js 22、pnpm 10、Rust 1.90 或更高版本。

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
pnpm install --frozen-lockfile
APPLE_DEVELOPMENT_TEAM=ABCDE12345 pnpm tauri ios init --ci
```

执行 `init` 后，同样需要为 `src-tauri/gen/apple` 下的 `Info.plist` 补齐横竖屏方向（`UISupportedInterfaceOrientations`、`UISupportedInterfaceOrientations~iphone`、`UISupportedInterfaceOrientations~ipad`）与 ATS 配置（`NSAppTransportSecurity.NSAllowsArbitraryLoads = true`），具体命令可参考 [`.github/workflows/build-ios.yml`](../.github/workflows/build-ios.yml)。

随后执行无签名构建脚本：

```bash
VERSION="$(node -p "require('./package.json').version")"
bash scripts/build-ios-unsigned.sh "$VERSION"
```

产物位于 `artifacts/HGhub_${VERSION}_ios.ipa`。

> **脚本说明**：Tauri 2.10.1 暂不提供 `ios build --no-sign` 参数，且生成的 Xcode 配置名为小写 `debug` / `release`（若误传大写 `Release`，`xcodebuild` 会静默编成 Debug 包）。因此 `scripts/build-ios-unsigned.sh` 会在后台启动 `pnpm tauri ios build --open --ci --features custom-protocol` 以保持 release 选项服务存活，再显式调用 `xcodebuild build -configuration release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""` 完成打包，并在打包前校验产物为 `arm64` Mach-O 且不包含开发期 `localhost:1420` 字符串。

## 签名与安装

- **产物状态**：未签名 Release IPA（包内 `0` 个 `_CodeSignature`、`0` 个 `embedded.mobileprovision`）。
- **安装方式**：需用户自行签名后安装，可使用全能签、SideStore、AltStore 等自签工具，或在支持的系统版本上通过 TrollStore 安装。
- **签名复杂度**：包内无任何 App Extension（`PlugIns/` 为 `0`），**单个 App ID 个人证书即可直接签名**，不存在小组件或嵌套扩展签名冲突。
- **系统要求**：iOS 15.0+（`arm64` 真机）。
- **真机实测**：已通过全能签签名安装到 iOS 真机并运行通过，基础播放与插件功能可用。

## 已知坑与排查

| 问题现象 | 原因 | 解决方法 |
| --- | --- | --- |
| 插件导入或订阅请求被拦截 | 严格安全模式默认拦截非 `198.18.0.0/15` 网段的代理 Fake-IP（例如 Clash Mi 等客户端使用自定义 Fake-IP 网段时） | 在应用设置中**关闭严格安全模式** |
| 本地文件导入插件报 `No such file` | iOS 端通过本地文件选择器读取导入文件存在路径问题 | **改用订阅 URL 方式导入** |
| `raw.githubusercontent.com` / `cdn.jsdelivr.net` 订阅超时或无法访问 | 中国大陆网络直连相关域名可能受限 | 临时关闭冲突代理或切换网络后导入，或将插件 `.js` / `manifest.json` 自托管、经自有镜像地址后通过 URL 导入 |
| 列表中看不到成人分类源 | 应用默认内容范围为“标准” | 在应用设置中将内容范围切换至**成人档** |
| 需要网页登录鉴权的插件无法使用 | Windows 与 Android 的内置网页登录 WebView（`web-login`）在 iOS 端尚未实现 | 暂仅支持无需独立网页登录的插件 |

## 插件源与导入经验

> **声明**：以下内容为社区第三方插件源示例，与 HGhub 上游项目无官方隶属或维护关系。维护者不分发第三方内容插件，也不承诺第三方站点持续可用；详情见[项目声明与维护范围](PROJECT_POLICY.md)。

社区插件源仓库：`CoderL98/hghub-plugins`（收录约 21 个源；真机实测约 10 个可用，其余不可用主要源于源站自身失效或网络限制）。

Manifest 订阅地址：

- GitHub Raw：`https://raw.githubusercontent.com/CoderL98/hghub-plugins/main/manifest.json`
- jsDelivr 镜像：`https://cdn.jsdelivr.net/gh/CoderL98/hghub-plugins@main/manifest.json`

推荐导入步骤：

1. **先调整安全设置**：若使用 Clash Mi 等自定义 Fake-IP 网段的代理客户端，先在 HGhub 设置中**关闭严格安全模式**，避免订阅请求被误拦。
2. **调整内容范围**：应用默认处于“标准”档，不会展示成人分类源；如需查看对应源，在设置中将内容范围切换至**成人档**。
3. **通过订阅 URL 导入**：iOS 端本地文件导入目前会报 `No such file`，请直接使用上述 Manifest 订阅 URL 导入，不要走本地文件选择器。
4. **处理订阅直连受限**：若 Raw / jsDelivr 订阅拉取失败或超时，可尝试临时关闭冲突 VPN/代理、切换网络，或将所需的 `manifest.json` 与插件 `.js` 文件自托管到自己可访问的镜像地址后再通过 URL 导入。

## 许可证

本项目及本贡献遵循上游 [PolyForm Noncommercial 1.0.0](../LICENSE) 许可证，仅供个人非商业学习与使用，禁止任何商业用途。
