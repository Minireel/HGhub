//! Windows NSH desktop host. HPP (and its patched QuickJS runtime) runs exclusively
//! in this child. Only the NSH owner holds these two anonymous stdio pipes.
use hghub_hpp::{ipc, network_policy, proxy, PluginError, PluginManager, Result};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{
    fs::{self, File},
    io::{self, BufRead, Read, Write},
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Duration,
};
use tokio::{sync::Semaphore, task::JoinSet};

#[cfg(windows)]
mod desktop;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
mod macos_login;
#[cfg(target_os = "linux")]
mod linux_probe;
#[cfg(any(windows, target_os = "macos"))]
mod player;
#[cfg(windows)]
mod windows_login {
    // The only reference to Tauri in this implementation is its re-export of url::Url.
    use url as tauri;
    include!("../../core/windows-host/windows_login.rs");
}
#[path = "../../core/windows-host/logging.rs"]
mod logging;

#[derive(Deserialize)]
struct Request {
    id: u64,
    command: String,
    #[serde(default)]
    args: Value,
}

struct Host {
    root: PathBuf,
    manager: Arc<PluginManager>,
    preferences: Mutex<()>,
    // Never allow two portable instances to mutate a common plugin index.
    _lock: File,
}

fn field<'a>(args: &'a Value, key: &str) -> Result<&'a str> {
    args[key]
        .as_str()
        .ok_or_else(|| PluginError::invalid(format!("缺少 {key}")))
}

impl Host {
    fn open() -> Result<Self> {
        let root = match std::env::var_os("HG_NSH_DATA_DIR") {
            Some(dir) => PathBuf::from(dir),
            None => {
                let exe = std::env::current_exe()?;
                let dir = exe
                    .parent()
                    .ok_or_else(|| PluginError::internal("无法定位程序目录"))?;
                #[cfg(target_os = "macos")]
                let app_support = if dir
                    .ancestors()
                    .any(|a| a.extension().is_some_and(|e| e == "app"))
                {
                    std::env::var_os("HOME")
                        .map(|h| PathBuf::from(h).join("Library/Application Support/HGhub"))
                } else {
                    None
                };
                #[cfg(not(target_os = "macos"))]
                let app_support: Option<PathBuf> = None;
                match app_support {
                    Some(path) => path,
                    None => {
                        let portable = if dir.ends_with("nsh/assets/@hghub") {
                            dir.ancestors().nth(3).unwrap_or(dir)
                        } else {
                            dir
                        };
                        portable.join("HGhub.data")
                    }
                }
            }
        };
        if !root.is_absolute() {
            return Err(PluginError::invalid("应用数据目录必须是绝对路径"));
        }
        fs::create_dir_all(&root)?;
        let lock = File::options()
            .create(true)
            .read(true)
            .write(true)
            .truncate(false)
            .open(root.join("session.lock"))?;
        lock.try_lock()
            .map_err(|_| PluginError::internal("无法锁定数据目录，请检查是否已经启动 HGhub"))?;
        network_policy::bind_security(&root);
        proxy::bind(&root);
        let manager = PluginManager::open(root.join("hpp"))?;
        #[cfg(windows)]
        let manager = match windows_login::WindowsLogin::detect() {
            Some(provider) => manager.with_web_login(Arc::new(provider)),
            None => manager,
        };
        #[cfg(target_os = "macos")]
        let manager = match macos_login::MacosLogin::detect() {
            Some(provider) => manager.with_web_login(Arc::new(provider)),
            None => manager,
        };
        Ok(Self {
            root,
            manager: Arc::new(manager),
            preferences: Mutex::new(()),
            _lock: lock,
        })
    }

    fn prefs(&self, update: Option<&Value>) -> Result<Value> {
        let _guard = self
            .preferences
            .lock()
            .map_err(|_| PluginError::internal("偏好锁失败"))?;
        let path = self.root.join("preferences.json");
        let mut preferences: serde_json::Map<String, Value> = match fs::read(&path) {
            Ok(bytes) => match serde_json::from_slice(&bytes) {
                Ok(prefs) => prefs,
                Err(_) => {
                    // Recovery must never discard a user's edits or touch the HPP library.
                    let stamp = std::time::SystemTime::now()
                        .duration_since(std::time::UNIX_EPOCH)
                        .unwrap_or_default()
                        .as_nanos();
                    fs::rename(
                        &path,
                        self.root.join(format!("preferences.invalid-{stamp}.json")),
                    )?;
                    Default::default()
                }
            },
            Err(e) if e.kind() == io::ErrorKind::NotFound => Default::default(),
            Err(e) => return Err(e.into()),
        };
        if let Some(args) = update {
            let key = field(args, "key")?;
            let value = args
                .get("value")
                .ok_or_else(|| PluginError::invalid("缺少 value"))?;
            preferences.insert(key.into(), value.clone());
            let mut tmp = tempfile::NamedTempFile::new_in(&self.root)?;
            serde_json::to_writer(&mut tmp, &preferences)
                .map_err(|_| PluginError::internal("偏好序列化失败"))?;
            tmp.as_file().sync_all()?;
            tmp.persist(&path).map_err(|e| e.error)?;
        }
        Ok(Value::Object(preferences))
    }

    async fn dispatch(&self, request: Request) -> Result<Value> {
        let args = request.args;
        match request.command.as_str() {
            "hpp_manage" => {
                let action = field(&args, "action")?.to_owned();
                let params = args
                    .get("params")
                    .or_else(|| args.get("payload"))
                    .cloned()
                    .unwrap_or_else(|| json!({}));
                ipc::dispatch(&self.manager, action, params).await
            }
            "app_boot" => Ok(json!({"strict_security":network_policy::strict_security()})),
            "security_set" => {
                let strict = args["strict"]
                    .as_bool()
                    .or_else(|| args["strictNetwork"].as_bool())
                    .ok_or_else(|| PluginError::invalid("严格安全模式必须是布尔值"))?;
                network_policy::set_strict_security(strict).map_err(PluginError::internal)?;
                Ok(json!(network_policy::strict_security()))
            }
            #[cfg(target_os = "linux")]
            "media_capabilities" => tokio::task::spawn_blocking(linux_probe::capabilities)
                .await
                .map_err(|_| PluginError::internal("无法探测本机解码器")),
            "debug_log" => {
                logging::append_debug(&self.root, field(&args, "msg")?)
                    .map_err(PluginError::internal)?;
                Ok(Value::Null)
            }
            #[cfg(any(windows, target_os = "macos"))]
            "player" => {
                let manager = self.manager.clone();
                tokio::task::spawn_blocking(move || {
                    player::run(&args, &manager).map_err(PluginError::internal)
                })
                .await
                .map_err(|_| PluginError::internal("播放器操作中断"))?
            }
            #[cfg(windows)]
            "pick_plugin_files"
            | "pick_plugin_directory"
            | "media_capabilities"
            | "open_url"
            | "open_external_media" => {
                tokio::task::spawn_blocking(move || desktop::run(&request.command, &args))
                    .await
                    .map_err(|_| PluginError::internal("系统窗口操作中断"))?
            }
            #[cfg(target_os = "macos")]
            "pick_plugin_files"
            | "pick_plugin_directory"
            | "media_capabilities"
            | "open_url"
            | "open_external_media" => {
                tokio::task::spawn_blocking(move || macos::run(&request.command, &args))
                    .await
                    .map_err(|_| PluginError::internal("系统窗口操作中断"))?
            }
            _ => Err(PluginError::new("UNSUPPORTED", "当前宿主不支持此操作")),
        }
    }
}

fn reply(id: u64, result: Result<Value>) {
    let response = match result {
        Ok(data) => json!({"id":id,"ok":true,"data":data}),
        Err(error) => json!({"id":id,"ok":false,"error":error}),
    };
    let mut line = response.to_string().into_bytes();
    line.push(b'\n');
    let mut out = io::stdout().lock();
    if out.write_all(&line).and_then(|_| out.flush()).is_err() {
        std::process::exit(0);
    }
}

fn main() -> io::Result<()> {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .worker_threads(4)
        .build()?;
    let _enter = runtime.enter();
    let host = Host::open().map(Arc::new);
    let mut reader = io::stdin().lock();
    let mut calls = JoinSet::new();
    let slots = Arc::new(Semaphore::new(64));
    loop {
        let mut line = Vec::new();
        if reader
            .by_ref()
            .take(16 * 1024 * 1024 + 1)
            .read_until(b'\n', &mut line)?
            == 0
        {
            break;
        }
        if line.len() > 16 * 1024 * 1024 {
            if !line.ends_with(b"\n") {
                reader.skip_until(b'\n')?;
            }
            reply(0, Err(PluginError::invalid("请求过长")));
            continue;
        }
        let Ok(req) = serde_json::from_slice::<Request>(&line) else {
            reply(0, Err(PluginError::invalid("请求格式无效")));
            continue;
        };
        let id = req.id;
        let host = match &host {
            Ok(h) => h.clone(),
            Err(e) => {
                reply(id, Err(e.clone()));
                continue;
            }
        };
        // Preserve FIFO order of fast successive preference changes made
        // in the same render turn. Plugin calls stay independently cancellable.
        if matches!(req.command.as_str(), "prefs_get" | "prefs_set") {
            reply(
                id,
                host.prefs((req.command == "prefs_set").then_some(&req.args)),
            );
            continue;
        }
        // Cancelling a busy plugin must never queue behind the same outstanding calls.
        let permit = if req.command == "hpp_manage" && req.args["action"] == "cancel" {
            None
        } else if let Ok(permit) = slots.clone().try_acquire_owned() {
            Some(permit)
        } else {
            reply(id, Err(PluginError::new("RATE_LIMITED", "并发请求过多")));
            continue;
        };
        while calls.try_join_next().is_some() {}
        calls.spawn(async move {
            let _permit = permit;
            let result = tokio::spawn(async move { host.dispatch(req).await })
                .await
                .unwrap_or_else(|_| Err(PluginError::internal("宿主请求中断")));
            reply(id, result);
        });
    }
    runtime.block_on(async {
        let _ = tokio::time::timeout(Duration::from_secs(2), async {
            while calls.join_next().await.is_some() {}
        })
        .await;
        calls.abort_all();
    });
    #[cfg(any(windows, target_os = "macos"))]
    player::shutdown();
    drop(_enter);
    runtime.shutdown_timeout(Duration::from_secs(1));
    Ok(())
}
