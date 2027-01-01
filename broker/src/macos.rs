//! macOS native desktop services for the trusted HGhub application.
//! Plugin code cannot access this transport, a shell, NSH, or the picker.
use super::{field, network_policy, PluginError, Result};
use serde_json::{json, Value};
use std::process::{Command, Stdio};

pub fn run(command: &str, args: &Value) -> Result<Value> {
    match command {
        "media_capabilities" => Ok(probe()),
        "pick_plugin_files" => {
            let paths = pick_files()?;
            Ok(json!(paths))
        }
        "pick_plugin_directory" => {
            let path = pick_directory()?;
            Ok(json!(path))
        }
        "open_url" | "open_external_media" => {
            let target = field(args, "url")?;
            let target = if command == "open_external_media" {
                hghub_hpp::model::url(target, true, true)?;
                target.to_owned()
            } else {
                network_policy::parse_target(target)
                    .map_err(PluginError::invalid)?
                    .to_string()
            };
            let status = Command::new("/usr/bin/open")
                .arg("--")
                .arg(&target)
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map_err(|e| PluginError::internal(format!("无法调用系统打开工具：{e}")))?;
            if !status.success() {
                return Err(PluginError::internal("系统无法打开该地址，请检查默认应用"));
            }
            Ok(Value::Null)
        }
        _ => Err(PluginError::new("UNSUPPORTED", "不支持此系统操作")),
    }
}

fn run_osascript(script: &str) -> Result<Option<String>> {
    let output = Command::new("/usr/bin/osascript")
        .arg("-e")
        .arg(script)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| PluginError::internal(format!("无法打开文件选择器：{e}")))?;
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        // AppleScript error -128 is "User canceled".
        if stderr.contains("-128") || stderr.contains("User canceled") {
            return Ok(None);
        }
        return Err(PluginError::internal(format!(
            "文件选择器返回错误：{}",
            stderr.trim()
        )));
    }
    let text = String::from_utf8_lossy(&output.stdout).trim().to_owned();
    if text.is_empty() {
        return Ok(None);
    }
    Ok(Some(text))
}

fn pick_files() -> Result<Vec<String>> {
    let script = r#"
try
    set selected to choose file of type {"js", "mjs", "json"} with prompt "导入 HPP 插件或列表" with multiple selections allowed
    set out to ""
    repeat with itemRef in selected
        set out to out & (POSIX path of itemRef) & linefeed
    end repeat
    return out
on error number -128
    return ""
end try
"#;
    let Some(stdout) = run_osascript(script)? else {
        return Ok(vec![]);
    };
    Ok(stdout
        .lines()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect())
}

fn pick_directory() -> Result<Option<String>> {
    let script = r#"
try
    set selected to choose folder with prompt "选择插件目录"
    return POSIX path of selected
on error number -128
    return ""
end try
"#;
    run_osascript(script)
}

fn probe() -> Value {
    // AVFoundation / AVPlayer on macOS natively decodes H.264 and HEVC in both
    // progressive MP4 and HLS containers.
    json!({
        "codecs": ["h264", "hevc"],
        "formats": ["progressive", "hls"]
    })
}
