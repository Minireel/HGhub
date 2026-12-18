# Android NSH native host

独立 Android 预览壳用 NSH 的 Android View 渲染 UI；Media3 提供播放器 TextureView。旧 Tauri APK 的包名、构建与 Android 7 支持不变。新壳最低 API 26。包体的 ABI 应包含 arm64-v8a、armeabi-v7a 和 x86_64，分别核对 NSH AAR 和 HPP JNI 库。

## 编译和行为边界

- 完整保留源码包的 `hghub-nsh/`（不要只复制 `android/native/`），用原项目锁定的 Rust 1.100.1、NDK r28c 与宿主 libclang。设置 ANDROID_NDK_HOME 后，从 android 目录执行 bash native/build-libs.sh；需要分别安装 aarch64-linux-android、armv7-linux-androideabi、x86_64-linux-android Rust target。可用 HG_NSH_JNI_DIR 自定义 jniLibs 路径。脚本固定 API 26，若只做 ARM64 试验可指定 arm64-v8a，但不能将它标为全 ABI 构建。
- JNI 使用原 hghub-hpp、固定 dispatcher、协议与原有定制 rquickjs-sys。只向本地可信的 NSH UI 注册 JSON 请求/响应，不往插件运行时或登录 WebView 注入 UI bridge。初始化 NDK context 供 HPP 原有系统代理代码使用。
- HPP 正常准备并持有播放会话。原生端用 sessionId 和 version（首个版本是 0）向同一管理器取 URL 与格式。Media3 显式使用 HLS MIME；回环数据源不跟随播放器侧重定向、不经代理，也不发送上游凭据。每次加载根清单、子清单、分片、密钥时都重新检查端口、会话、版本和路径；上游 HTTP/TLS/Range 由原 HPP 处理。
- 首帧、进度、缓冲和错误是原生事件，均含 sessionId/version。下一集和过期刷新使用新会话或版本，旧回调无效。普通退后台原生暂停；仅系统画中画开启时继续。手势和三键返回优先交给 NSH UI 逐层消费；系统栏恢复在退出全屏时恢复。NSH View 处理 safe-area/IME 窗口内边距。
- 文件导入使用 Android 系统文件选择器，只允许读取本次选择的 content URI，目录内相对路径不能超出授权树。复制安装到 HPP 私有目录后，插件不依赖源文件长期授权。不申请「管理所有文件」或存储通配权限。关闭文件授权仅影响后续读取，不删除已安装插件。
- Web 登录复用专用进程的既有隔离 Activity，Android 9（API 28）且系统 WebView 支持 GET_COOKIE_INFO 才向 HPP 声明支持。只在登录才使用 WebView；API 26/27 的其他原生功能不受影响。登录结果由 HPP 完成同源与条件校验，绝不转给 NSH UI。

## 验收层次

- JNI Android release 链接：核对各 ELF 架构、LOAD 对齐、JNI 导出与 APK 内两份本机库。API 35、实际 NSH/Media3/WebKit AAR 下 Kotlin 编译不能替代真机运行。
- AndroidBoundarySmoke.kt 是纯 JVM 边界回归，仅需要同目录 Kotlin 主源码中的 MediaEndpoint、PublicLink、PluginDocumentPaths；检查原生媒体初始版本 0 与刷新版本、资源入口、公开外链和 SAF 路径规则，不启动 Android 或插件。
- 在真实设备验证 SAF 多选、取消和重新授权，Android 8/9/15 分别检查登录门槛、状态栏、切换三键与手势导航、横竖屏、键盘。播放需有合成或获授权素材的 MP4、HLS-TS、HLS-fMP4；看见首帧及时间推进后再验证暂停恢复、拖动、换集、刷新和关闭释放。APK 静态检查或返回 HPP URL 不是播放完成证据。
