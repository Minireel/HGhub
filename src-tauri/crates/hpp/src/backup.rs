//! Portable user-data backup (`hghub-backup` v1).
//!
//! Never reads or writes cookies, plugin `storage.json`, `.updates/` or caches.
//! Import validates the whole archive in memory before touching disk, then writes
//! files atomically; callers restart the host so `PluginManager::open` reloads cleanly.
use crate::{model::Meta, runtime, store::atomic_write, PluginError, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    io::{Read, Write},
    path::{Path, PathBuf},
};
use zip::{write::SimpleFileOptions, CompressionMethod, ZipArchive, ZipWriter};

const FORMAT: &str = "hghub-backup";
const MAX_ARCHIVE_BYTES: usize = 512 * 1024 * 1024;
const MAX_ENTRY_BYTES: u64 = 32 * 1024 * 1024;
const MAX_TOTAL_UNPACKED: u64 = 512 * 1024 * 1024;
const HPP_FILES: [&str; 5] = [
    "index.json",
    "groups.json",
    "library.json",
    "resolver-preferences.json",
    "updates.json",
];

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Manifest {
    format: String,
    version: u64,
    source_platform: String,
    files: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupImportResult {
    pub source_platform: String,
    pub plugin_count: usize,
    pub skipped_plugins: Vec<String>,
    pub flutter_preferences: Value,
    pub flutter_sources: Option<Value>,
    pub tauri_local_preferences: Option<Value>,
}

fn invalid(msg: impl Into<String>) -> PluginError {
    PluginError::invalid(msg.into())
}

pub fn is_allowed_entry(path: &str) -> bool {
    if path.is_empty() || path.starts_with('/') || path.contains('\\') || path.contains(':') || path.ends_with('/') {
        return false;
    }
    let parts: Vec<&str> = path.split('/').collect();
    if parts.iter().any(|p| p.is_empty() || *p == "." || *p == "..") {
        return false;
    }
    if path == "manifest.json" || path == "app/preferences.json" || path == "app/sources.json" {
        return true;
    }
    if let Some(rest) = path.strip_prefix("hpp/plugins/") {
        let mut it = rest.split('/');
        let id = it.next().unwrap_or("");
        let file = it.next();
        let id_bytes = id.as_bytes();
        let id_valid = !id_bytes.is_empty()
            && (id_bytes[0].is_ascii_alphanumeric())
            && id_bytes.iter().all(|b| b.is_ascii_alphanumeric() || b".-_".contains(b))
            && !id.contains("..");
        return it.next().is_none() && id_valid && file == Some("plugin.js");
    }
    if let Some(rest) = path.strip_prefix("hpp/") {
        return HPP_FILES.contains(&rest);
    }
    false
}

fn json_bytes(value: &Value) -> Result<Vec<u8>> {
    serde_json::to_vec_pretty(value).map_err(|e| PluginError::internal(format!("序列化备份失败：{e}")))
}

fn parse_json(bytes: &[u8], label: &str) -> Result<Value> {
    serde_json::from_slice(bytes).map_err(|_| invalid(format!("{label} 不是有效的 JSON")))
}

fn validate_hpp_json(name: &str, bytes: &[u8]) -> Result<Value> {
    let value = parse_json(bytes, name)?;
    match name {
        "index.json" => {
            let entries = value.as_array().ok_or_else(|| invalid("index.json 必须为数组"))?;
            let mut ids = BTreeSet::new();
            for entry in entries {
                if entry.get("enabled").is_some_and(|v| !v.is_boolean()) {
                    return Err(invalid("index.json enabled 字段必须为布尔值"));
                }
                let meta = entry.get("meta").cloned().unwrap_or(Value::Null);
                let m = Meta::parse(meta).map_err(|_| invalid("index.json 插件元信息无效"))?;
                if !ids.insert(m.id) {
                    return Err(invalid("index.json 存在重复插件 ID"));
                }
            }
        }
        "library.json" | "updates.json" => {
            if !value.is_object() {
                return Err(invalid(format!("{name} 必须为对象")));
            }
        }
        "resolver-preferences.json" => {
            let obj = value.as_object().ok_or_else(|| invalid("resolver-preferences.json 必须为对象"))?;
            if obj.values().any(|v| !v.is_string()) {
                return Err(invalid("resolver-preferences.json 的值必须为字符串"));
            }
        }
        "groups.json" => {
            let groups = value.get("groups").and_then(Value::as_array).ok_or_else(|| invalid("groups.json 缺少 groups 数组"))?;
            let mut ids = BTreeSet::new();
            for group in groups {
                let id = group.get("id").and_then(Value::as_str).unwrap_or("");
                let name_ok = group.get("name").and_then(Value::as_str).is_some_and(|n| !n.trim().is_empty());
                let plugins_ok = group.get("pluginIds").and_then(Value::as_array)
                    .is_some_and(|arr| arr.iter().all(|v| v.as_str().is_some_and(|s| !s.is_empty())));
                if id.is_empty() || !ids.insert(id.to_string()) || !name_ok || !plugins_ok {
                    return Err(invalid("groups.json 插件组格式无效"));
                }
            }
            if let Some(selected) = value.get("selectedId").filter(|v| !v.is_null()) {
                let sel = selected.as_str().ok_or_else(|| invalid("groups.json selectedId 无效"))?;
                if !ids.contains(sel) {
                    return Err(invalid("groups.json 选中的插件组不存在"));
                }
            }
        }
        _ => {}
    }
    Ok(value)
}

fn clean_updates_json(value: &Value) -> Value {
    let mut obj = value.as_object().cloned().unwrap_or_default();
    obj.retain(|k, _| matches!(k.as_str(), "policy" | "subscriptions" | "checked"));
    if !obj.get("policy").is_some_and(Value::is_object) {
        obj.insert("policy".into(), json!({"checkOnStartup": false, "autoInstall": false}));
    }
    if !obj.get("subscriptions").is_some_and(Value::is_array) {
        obj.insert("subscriptions".into(), json!([]));
    }
    Value::Object(obj)
}

fn version_cmp(a: &str, b: &str) -> std::cmp::Ordering {
    let parse = |s: &str| -> Vec<u64> { s.split(|c: char| !c.is_ascii_digit()).filter_map(|n| n.parse().ok()).take(4).collect() };
    parse(a).cmp(&parse(b))
}

pub fn read_and_validate_archive(bytes: &[u8]) -> Result<(
    String,
    BTreeMap<String, Value>, // JSON files
    BTreeMap<String, String>, // plugin.js by plugin id
    Value, // app/preferences.json
    Option<Value>,
    Option<Value>,
)> {
    if bytes.len() > MAX_ARCHIVE_BYTES {
        return Err(invalid("备份文件过大"));
    }
    let mut zip = ZipArchive::new(std::io::Cursor::new(bytes)).map_err(|_| invalid("备份 ZIP 无法读取或已损坏"))?;
    if zip.len() > 10_000 {
        return Err(invalid("备份条目数量异常"));
    }
    let mut raw = BTreeMap::<String, Vec<u8>>::new();
    let mut total_unpacked = 0u64;
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i).map_err(|_| invalid("备份条目读取失败"))?;
        if entry.is_dir() {
            continue;
        }
        let name = entry.name().to_string();
        if entry.is_symlink() || entry.unix_mode().is_some_and(|m| m & 0o170000 == 0o120000) {
            return Err(invalid("备份不允许包含符号链接"));
        }
        if !is_allowed_entry(&name) {
            return Err(invalid(format!("备份包含不允许的路径：{name}")));
        }
        if raw.contains_key(&name) {
            return Err(invalid(format!("备份包含重复条目：{name}")));
        }
        total_unpacked += entry.size();
        if total_unpacked > MAX_TOTAL_UNPACKED || entry.size() > MAX_ENTRY_BYTES {
            return Err(invalid("备份解压后体积过大"));
        }
        let mut buf = Vec::new();
        entry.read_to_end(&mut buf).map_err(|_| invalid("备份解压失败"))?;
        raw.insert(name, buf);
    }
    let manifest: Manifest = serde_json::from_slice(raw.get("manifest.json").ok_or_else(|| invalid("备份缺少 manifest.json"))?)
        .map_err(|_| invalid("manifest.json 格式无效"))?;
    if manifest.format != FORMAT {
        return Err(invalid("不是 HGhub 备份文件"));
    }
    if manifest.version != 1 {
        return Err(invalid(format!("不支持的备份格式版本：{}", manifest.version)));
    }
    if manifest.source_platform != "tauri" && manifest.source_platform != "flutter" {
        return Err(invalid("manifest.json 的 sourcePlatform 无效"));
    }
    let mut listed = BTreeSet::new();
    for f in &manifest.files {
        if !is_allowed_entry(f) || f == "manifest.json" {
            return Err(invalid(format!("manifest.json 包含非法路径：{f}")));
        }
        if !listed.insert(f.clone()) {
            return Err(invalid(format!("manifest.json 的 files 含重复项：{f}")));
        }
        if !raw.contains_key(f) {
            return Err(invalid(format!("manifest.json 声明的文件不在 ZIP 中：{f}")));
        }
    }
    if raw.keys().any(|k| k != "manifest.json" && !listed.contains(k)) {
        return Err(invalid("ZIP 中包含未在 manifest.files 声明的文件"));
    }
    let prefs = parse_json(raw.get("app/preferences.json").ok_or_else(|| invalid("备份缺少 app/preferences.json"))?, "app/preferences.json")?;
    if !prefs.is_object() {
        return Err(invalid("app/preferences.json 必须为对象"));
    }

    let mut jsons = BTreeMap::new();
    for name in HPP_FILES {
        if let Some(data) = raw.get(&format!("hpp/{name}")) {
            jsons.insert(name.to_string(), validate_hpp_json(name, data)?);
        }
    }
    for extra in ["app/sources.json", "app/tauri-local-preferences.json"] {
        if let Some(data) = raw.get(extra) {
            let v = parse_json(data, extra)?;
            if !v.is_object() {
                return Err(invalid(format!("{extra} 必须为对象")));
            }
            jsons.insert(extra.to_string(), v);
        }
    }

    let mut plugins = BTreeMap::new();
    for (path, data) in &raw {
        if !path.starts_with("hpp/plugins/") {
            continue;
        }
        let code = std::str::from_utf8(data).map_err(|_| invalid(format!("{path} 不是 UTF-8 文本")))?;
        let meta = runtime::inspect(code).map_err(|e| invalid(format!("备份中的插件代码无效（{path}）：{e}")))?;
        if !path.starts_with(&format!("hpp/plugins/{}/", meta.id)) {
            return Err(invalid(format!("插件目录名与插件 ID 不一致：{path}")));
        }
        plugins.insert(meta.id.clone(), code.to_string());
    }

    if let Some(index) = jsons.get("index.json") {
        for entry in index.as_array().unwrap() {
            let id = entry["meta"]["id"].as_str().unwrap();
            if !plugins.contains_key(id) {
                return Err(invalid(format!("插件 {id} 在 index.json 中但缺少 plugin.js")));
            }
        }
    }

    let flutter_sources = jsons.get("app/sources.json").cloned();
    let tauri_local = jsons.get("app/tauri-local-preferences.json").cloned();
    jsons.remove("app/sources.json");
    jsons.remove("app/tauri-local-preferences.json");
    Ok((manifest.source_platform, jsons, plugins, prefs, flutter_sources, tauri_local))
}

pub fn build_archive(
    hpp_dir: &Path,
    flutter_prefs: &Value,
    flutter_sources: &Value,
    tauri_local_prefs: &Value,
) -> Result<Vec<u8>> {
    let mut files = BTreeMap::<String, Vec<u8>>::new();
    for name in HPP_FILES {
        let path = hpp_dir.join(name);
        if path.exists() {
            let data = std::fs::read(&path)?;
            let clean = if name == "updates.json" {
                json_bytes(&clean_updates_json(&parse_json(&data, name)?))?
            } else {
                data
            };
            files.insert(format!("hpp/{name}"), clean);
        }
    }
    let index_path = hpp_dir.join("index.json");
    if index_path.exists() {
        let arr: Vec<Value> = serde_json::from_slice(&std::fs::read(&index_path)?)
            .map_err(|_| invalid("当前 index.json 损坏"))?;
        for entry in arr {
            let id = entry.get("meta").and_then(|m| m.get("id")).and_then(Value::as_str).unwrap_or("");
            if !id.is_empty() {
                let code = hpp_dir.join(id).join("plugin.js");
                if code.exists() {
                    files.insert(format!("hpp/plugins/{id}/plugin.js"), std::fs::read(code)?);
                }
            }
        }
    }
    files.insert("app/preferences.json".into(), json_bytes(flutter_prefs)?);
    files.insert("app/sources.json".into(), json_bytes(flutter_sources)?);
    files.insert("app/tauri-local-preferences.json".into(), json_bytes(tauri_local_prefs)?);

    let created_at = time::OffsetDateTime::now_utc()
        .format(&time::format_description::well_known::Rfc3339)
        .unwrap_or_else(|_| "1970-01-01T00:00:00Z".into());
    let manifest = json!({
        "format": FORMAT,
        "version": 1,
        "sourcePlatform": "tauri",
        "createdAt": created_at,
        "files": files.keys().cloned().collect::<Vec<_>>(),
    });
    let mut out = Vec::new();
    {
        let cursor = std::io::Cursor::new(&mut out);
        let mut writer = ZipWriter::new(cursor);
        let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        writer.start_file("manifest.json", options).map_err(|e| PluginError::internal(format!("打包失败：{e}")))?;
        writer.write_all(&json_bytes(&manifest)?)?;
        for (name, data) in &files {
            writer.start_file(name, options).map_err(|e| PluginError::internal(format!("打包失败：{e}")))?;
            writer.write_all(data)?;
        }
        writer.finish().map_err(|e| PluginError::internal(format!("打包失败：{e}")))?;
    }
    Ok(out)
}

pub async fn import_archive(
    manager: &crate::PluginManager,
    hpp_dir: &Path,
    bytes: &[u8],
) -> Result<BackupImportResult> {
    let (source_platform, jsons, plugins, flutter_preferences, flutter_sources, tauri_local_preferences) =
        read_and_validate_archive(bytes)?;

    // Merge plugin entries: keep settings/endpoint from backup when plugin is in index.json.
    let index_arr = jsons.get("index.json").and_then(Value::as_array).cloned();
    let mut installed_count = 0usize;
    let mut skipped_plugins = Vec::new();

    let current_list = manager.list().await;
    for (id, code) in &plugins {
        let meta = runtime::inspect(code)?;
        let allow_downgrade = current_list.iter()
            .find(|p| p.meta.id == *id)
            .is_none_or(|p| version_cmp(&meta.version, &p.meta.version) != std::cmp::Ordering::Less);
        if !allow_downgrade {
            skipped_plugins.push(id.clone());
            continue;
        }
        // Validate and install via the existing HPP import path (writes plugin.js, runs runtime inspect).
        manager.import_code_mode(code.clone(), Some("backup".into()), true, true).await?;
        installed_count += 1;
    }

    // Write non-index HPP files before touching index.json; keep .bak rollback for safety.
    let mut backups: Vec<(PathBuf, Option<Vec<u8>>)> = Vec::new();
    for (name, value) in &jsons {
        if name == "index.json" {
            continue;
        }
        let target = hpp_dir.join(name);
        let prev = std::fs::read(&target).ok();
        let mut out = value.clone();
        if name == "updates.json" {
            out = clean_updates_json(&out);
        }
        backups.push((target.clone(), prev));
        atomic_write(&target, &json_bytes(&out)?)?;
    }

    // Restore index.json last so plugin list, enabled flags, settings and endpoints match the backup.
    // Newly installed plugins are already persisted in manager's index; overlay backup fields and drop entries absent from backup.
    if let Some(entries) = &index_arr {
        // Build clean index entries matching IndexEntry serde shape via existing index.json on disk.
        let disk_index: Vec<Value> = std::fs::read(hpp_dir.join("index.json")).ok()
            .and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        let clean_entry = |mut entry: Value, disk: &Value| {
            entry["meta"] = disk["meta"].clone();
            entry["codeSha256"] = disk["codeSha256"].clone();
            entry["usable"] = disk["usable"].clone();
            let mut clean = serde_json::Map::new();
            for key in ["meta", "enabled", "source", "origin", "usable", "settings", "endpoint", "codeSha256"] {
                if let Some(v) = entry.get(key) { clean.insert(key.to_string(), v.clone()); }
            }
            Value::Object(clean)
        };
        let mut merged: Vec<Value> = Vec::new();
        let mut seen = BTreeSet::new();
        for entry in entries.iter().cloned() {
            let id = entry["meta"]["id"].as_str().unwrap_or("").to_string();
            seen.insert(id.clone());
            if let Some(cur) = disk_index.iter().find(|e| e["meta"]["id"].as_str() == Some(id.as_str())) {
                if skipped_plugins.contains(&id) { merged.push(cur.clone()); }
                else { merged.push(clean_entry(entry, cur)); }
            }
        }
        // Keep local plugins absent from the backup as disabled rather than orphaning their directories.
        for cur in &disk_index {
            let id = cur["meta"]["id"].as_str().unwrap_or("").to_string();
            if !seen.contains(&id) {
                let mut local = cur.clone();
                local["enabled"] = Value::Bool(false);
                merged.push(local);
            }
        }
        let target = hpp_dir.join("index.json");
        let prev = std::fs::read(&target).ok();
        backups.push((target.clone(), prev));
        if let Err(e) = atomic_write(&target, &serde_json::to_vec_pretty(&merged).map_err(|e| PluginError::internal(e.to_string()))?) {
            for (path, old) in backups.into_iter().rev() {
                if let Some(bytes) = old { let _ = atomic_write(&path, &bytes); } else { let _ = std::fs::remove_file(path); }
            }
            return Err(e);
        }
    }

    Ok(BackupImportResult {
        source_platform,
        plugin_count: installed_count,
        skipped_plugins,
        flutter_preferences,
        flutter_sources,
        tauri_local_preferences,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE_PLUGIN: &str = r#"
export const meta = { id: "demo.source", name: "Demo", version: "1.2.0", protocol: 1, kind: "source", capabilities: {} };
export default () => ({});
"#;

    fn zip_bytes(entries: &[(&str, &[u8])]) -> Vec<u8> {
        let mut out = Vec::new();
        let mut w = ZipWriter::new(std::io::Cursor::new(&mut out));
        let opt = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
        for (name, data) in entries {
            w.start_file(*name, opt).unwrap();
            w.write_all(data).unwrap();
        }
        w.finish().unwrap().into_inner().clone()
    }

    #[test]
    fn rejects_traversal_cookies_storage_and_unknown_files() {
        for bad in ["../evil", "hpp/../index.json", "hpp/cookies.json", "hpp/p/storage.json", "hpp/.updates/a.json", "evil.js", "hpp/plugins/../plugin.js"] {
            assert!(!is_allowed_entry(bad), "{bad} should be rejected");
        }
        let manifest = serde_json::to_vec(&json!({
            "format": "hghub-backup", "version": 1, "sourcePlatform": "flutter",
            "createdAt": "2027-01-02T00:00:00Z", "files": ["hpp/cookies.json"]
        })).unwrap();
        let zip = zip_bytes(&[("manifest.json", &manifest), ("hpp/cookies.json", b"{}")]);
        assert!(read_and_validate_archive(&zip).is_err());
        assert!(read_and_validate_archive(&zip_bytes(&[("../manifest.json", b"{}")])).is_err());
    }

    #[test]
    fn rejects_unknown_version_and_unlisted_entries() {
        let manifest = serde_json::to_vec(&json!({
            "format": "hghub-backup", "version": 2, "sourcePlatform": "flutter", "files": ["app/preferences.json"]
        })).unwrap();
        assert!(read_and_validate_archive(&zip_bytes(&[("manifest.json", &manifest), ("app/preferences.json", b"{}")])).is_err());
        let manifest2 = serde_json::to_vec(&json!({
            "format": "hghub-backup", "version": 1, "sourcePlatform": "flutter", "files": []
        })).unwrap();
        assert!(read_and_validate_archive(&zip_bytes(&[("manifest.json", &manifest2), ("app/preferences.json", b"{}")])).is_err());
    }

    #[test]
    fn strips_temporary_update_candidates() {
        let raw = json!({
            "policy": {"checkOnStartup": true, "autoInstall": false},
            "subscriptions": [{"id":"s1","location":"https://example.invalid/l.json","name":"s","description":""}],
            "items": {"a": {"id": "a"}}, "checks": [1], "checked": {}
        });
        let clean = clean_updates_json(&raw);
        assert!(clean.get("items").is_none());
        assert!(clean.get("checks").is_none());
        assert_eq!(clean["policy"]["checkOnStartup"], true);
    }

    #[test]
    fn validates_flutter_backup_shape() {
        let manifest = serde_json::to_vec(&json!({
            "format": "hghub-backup", "version": 1, "sourcePlatform": "flutter",
            "createdAt": "2027-01-02T00:00:00Z",
            "files": ["hpp/index.json", "hpp/library.json", "hpp/groups.json", "hpp/plugins/demo.source/plugin.js", "app/preferences.json"]
        })).unwrap();
        let index = serde_json::to_vec(&json!([{"meta": {"id":"demo.source","name":"Demo","version":"1.2.0","protocol":1,"kind":"source"}, "enabled": true, "settings": {"k": "v"}}])).unwrap();
        let zip = zip_bytes(&[
            ("manifest.json", &manifest),
            ("hpp/index.json", &index),
            ("hpp/library.json", r#"{"entries":{}}"#.as_bytes()),
            ("hpp/groups.json", r#"{"groups":[{"id":"g1","name":"学习","pluginIds":["demo.source"]}],"selectedId":"g1"}"#.as_bytes()),
            ("hpp/plugins/demo.source/plugin.js", SAMPLE_PLUGIN.as_bytes()),
            ("app/preferences.json", r#"{"theme":"dark","home":{"mode":"全选","ids":[]}}"#.as_bytes()),
        ]);
        let (platform, jsons, plugins, prefs, _, _) = read_and_validate_archive(&zip).unwrap();
        assert_eq!(platform, "flutter");
        assert!(jsons.contains_key("groups.json"));
        assert!(plugins.contains_key("demo.source"));
        assert_eq!(prefs["theme"], "dark");
    }
}
