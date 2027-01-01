//! Explicit compatibility player, separate from the ordinary inline NSH <Video>.
//! No shell, arbitrary command arguments, URL, plugin-supplied path or named socket.
#[cfg(windows)]
use std::os::windows::process::CommandExt;
use std::{
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::Mutex,
};

use hghub_hpp::PluginManager;
use serde_json::{json, Value};

struct Playback {
    id: String,
    version: u64,
    process: Child,
}

impl Drop for Playback {
    fn drop(&mut self) {
        if !matches!(self.process.try_wait(), Ok(Some(_))) {
            let _ = self.process.kill();
            let _ = self.process.wait();
        }
    }
}

static PLAYER: Mutex<Option<Playback>> = Mutex::new(None);

pub fn shutdown() {
    if let Ok(mut state) = PLAYER.lock() {
        state.take();
    }
}

pub fn run(args: &Value, manager: &PluginManager) -> Result<Value, String> {
    let id = args["sessionId"].as_str().ok_or("缺少会话")?;
    let version = args["version"].as_u64().ok_or("缺少媒体版本")?;
    let mut state = PLAYER.lock().map_err(|_| "兼容播放器已退出")?;
    let ours = state
        .as_ref()
        .is_some_and(|s| s.id == id && s.version == version);
    match args["action"].as_str() {
        Some("close") => {
            if ours {
                state.take();
            }
            return Ok(Value::Null);
        }
        Some("poll") => {
            if !ours {
                return Ok(json!({"running":false}));
            }
            if let Some(player) = &mut *state {
                if let Some(status) = player.process.try_wait().map_err(|e| e.to_string())? {
                    state.take();
                    return Ok(json!({"running": false, "error": !status.success()}));
                }
            }
            return Ok(json!({"running":true}));
        }
        Some("open") => (),
        _ => return Err("未知播放器操作".into()),
    }
    let media = manager
        .native_media_for_session(id, version)
        .ok_or("媒体会话失效，请重试")?;
    let bin = find_mpv()?;
    let speed = args["speed"].as_f64().unwrap_or(1.0).clamp(0.25, 4.0);
    let volume = args["volume"].as_u64().unwrap_or(80).min(100);
    let start = args["position"]
        .as_f64()
        .unwrap_or(0.0)
        .clamp(0.0, 864000.0);
    let mut cmd = Command::new(&bin);
    #[cfg(windows)]
    cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW, the player owns its own GUI.
    if let Some(dir) = bin.parent() {
        cmd.current_dir(dir);
    }
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .args([
            "--no-config",
            "--no-ytdl",
            "--no-load-scripts",
            "--no-input-terminal",
            "--sub-auto=no",
            "--audio-file-auto=no",
            "--no-resume-playback",
            "--no-save-position-on-quit",
            "--no-keep-open",
            "--no-idle",
            "--osc=yes",
            "--title=HGhub",
            "--force-media-title=HGhub",
            "--hwdec=auto-safe",
            "--network-timeout=15",
        ])
        .arg(format!("--speed={speed}"))
        .arg(format!("--volume={volume}"));
    if args["muted"] == true {
        cmd.arg("--mute=yes");
    }
    if start > 0.0 {
        cmd.arg(format!("--start={start}"));
    }
    if let Some(subtitle) = args["subtitle"]
        .as_u64()
        .and_then(|index| media.playback["subtitles"].get(index as usize))
        .and_then(|track| track["url"].as_str())
    {
        cmd.arg(format!("--sub-file={subtitle}"));
    }
    cmd.arg("--").arg(media.url);
    state.take();
    let process = cmd
        .spawn()
        .map_err(|e| format!("无法启动兼容播放器：{e}"))?;
    *state = Some(Playback {
        id: id.to_owned(),
        version,
        process,
    });
    Ok(json!({"running": true}))
}

#[cfg(windows)]
fn find_mpv() -> Result<PathBuf, String> {
    let bin = std::env::current_exe()
        .map_err(|e| e.to_string())?
        .with_file_name("mpv")
        .join("mpv.exe");
    if !bin.is_file() {
        return Err("未找到随包附带的 mpv/mpv.exe，请完整解压便携包".into());
    }
    Ok(bin)
}

#[cfg(target_os = "macos")]
fn find_mpv() -> Result<PathBuf, String> {
    if let Ok(exe) = std::env::current_exe() {
        let bundled = exe.with_file_name("mpv").join("mpv");
        if bundled.is_file() {
            return Ok(bundled);
        }
    }
    for candidate in ["/opt/homebrew/bin/mpv", "/usr/local/bin/mpv"] {
        let path = PathBuf::from(candidate);
        if path.is_file() {
            return Ok(path);
        }
    }
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            let path = dir.join("mpv");
            if path.is_file() {
                return Ok(path);
            }
        }
    }
    Err("未找到兼容播放器 mpv，请运行 brew install mpv 后重试".into())
}
