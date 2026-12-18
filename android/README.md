# HGhub NSH · Android 测试版

这是 Android 8（API 26）及以上的独立原生预览，不替代 Android 7 仍能使用的
原版 Tauri APK。新包名为 com.hghub.nsh.preview；没有沿用旧包名、签名或存储。
既有 Windows 入口、打包与版本不受影响。本预览没有内置片源。

- UI：NSH 0.10.0 + TSX，复用 HPP 页面状态和插件协议。Android 首页、搜索、分类、
  我的及插件管理使用各自移动布局；播放器独立处理全屏、选集、触摸手势和画中画。
- 原生宿主：Kotlin 中的 NshView、Media3 异步播放、系统 SAF 文件/目录选择器、独立
  WebView 登录。同一个 NshView 挂载期间，竖横屏切换不重载整个页面/UI。
- JNI：另一个本地共享库封装原 HPP 与仓库定制 QuickJS，不把 HPP 和 NSH 的不同
  QuickJS 链接为一个库。调用仅走宿主通道；上游网络、Cookie 和临时媒体会话仍由 HPP
  管理。Media3 只取 HPP 给当前会话的回环地址，不接受任意外部媒体 URI。
- 权限：SAF 行为限在用户本次选中的文件/目录和此会话，不请求通用存储权限。登录态
  和插件数据留在本机隔离存储，Android 云备份关闭。本应用不接触 Tauri 数据。

## 构建独立 Release APK

需要 JDK 21、Gradle 8.12.1、SDK 35 / Build Tools 35.0.0、NDK r28c、Rust stable
及目标 ABI，和 NSH v0.10.0 CLI。安装官方同版本的生产 nsh.aar（非 nsh-dev.aar）：
[nsh-embed-android.zip](https://github.com/longbridge/nsh/releases/download/v0.10.0/nsh-embed-android.zip)。
其中生产 AAR SHA-256：
9fc0b6373dbbbbeab8941216e7a612663763fe2611647b791c57dc67acd41af7。
Media3 1.6.1、AndroidX WebKit 1.12.1 由 Gradle 以固定版本解析。

从本目录运行（使用自己的专用签名凭据；不要把凭据写进工程）：

~~~sh
export ANDROID_HOME=/path/to/android/sdk
export ANDROID_NDK_HOME=/path/to/android-ndk-r28c
export HG_NSH_ANDROID_AAR=/path/to/nsh.aar
export HG_NSH_JNI_DIR=/path/to/isolated/jniLibs
export HG_ANDROID_RELEASE_KEY=/private/signing/hghub-preview.p12
export HG_ANDROID_RELEASE_PASSWORD_FILE=/separate/private/password-file
# 默认签名别名 hghub-nsh-preview，可用 HG_ANDROID_RELEASE_ALIAS 覆盖
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
bash native/build-libs.sh
bash build-preview.sh /path/to/new-output-dir
~~~

默认生成一个通用 APK（含三种 ABI）和独立 ABI APK。为单一设备预览可在输出目录后
附加 arm64-v8a、armeabi-v7a 或 x86_64 来限制构建。build-preview.sh 使用临时目录
打包移动 TSX，验证能力清单及素材，只读取现有签名凭据，运行 zipalign、apksigner
verify 和 APK 静态审核。必须保留同一包名和签名才能覆盖升级测试包。

## 验收矩阵

| 检查 | 本轮环境 | 真机仍需确认 |
| --- | --- | --- |
| 入口与页面 | NSH Android 模拟视口的真实 App，独立宿主测试夹具；底栏、搜索范围、列表、浅色、IME 与 Back | 手势和三键导航的系统栏、刘海、安全区、键盘、不同屏幕 |
| 插件与片库 | JS 宿主夹具，加 Linux JVM→JNI→真实 HPP 的受控插件协议调用、中文、偏好持久化、错误边界 | 自己常用的真实插件、本地 JS/JSON 文件、选目录、订阅与 WebView 登录 |
| 播放器 | Media3 源码/原生宿主编译；原生组件模拟事件、触摸播放、选集/线路/倍速、滑动/拖动、中断、横竖屏切换状态 | 实机从 MP4、HLS TS 和 HLS fMP4 取帧/声音、字幕、倍速、画中画、OEM 手势冲突 |
| 发行与旧版 | 测试 APK 独立包名、API 26+、三种 ABI，APK 签名、对齐、无 Debug 开关和通用存储权限；未改 Tauri | 新旧两包同时安装、升级时保留 NSH 数据、Android 7 继续使用旧版 |

可用 NSH CLI 运行 mobile/test_screens.py 和 mobile/test_player.py 的隔离界面测试；
native/tests 验证 JNI 和宿主边界。没有 Android 模拟器/KVM 或实体设备连接时，不能
把此处的行为测试当成 Android 系统或真实视频解码验收。
