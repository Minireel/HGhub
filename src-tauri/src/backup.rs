use hghub_hpp::{backup, PluginError, Result};
use serde_json::Value;
use tauri::AppHandle;
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_fs::{FilePath, FsExt, OpenOptions};

fn io_err(e: impl std::fmt::Display) -> PluginError {
    PluginError::internal(format!("备份文件读写失败：{e}"))
}

fn open_file(app: &AppHandle, location: &str, write: bool) -> Result<std::fs::File> {
    let path: FilePath = location.parse().map_err(|_| PluginError::invalid("文件地址无效"))?;
    let mut opts = OpenOptions::new();
    if write {
        opts.write(true).create(true).truncate(true);
    } else {
        opts.read(true);
    }
    app.fs().open(path, opts).map_err(io_err)
}

fn default_backup_name() -> String {
    let now = time::OffsetDateTime::now_utc();
    format!(
        "HGhub-backup-{:04}{:02}{:02}-{:02}{:02}{:02}.zip",
        now.year(),
        u8::from(now.month()),
        now.day(),
        now.hour(),
        now.minute(),
        now.second()
    )
}

async fn write_zip_to_picked_location(app: AppHandle, bytes: Vec<u8>) -> Result<Option<String>> {
    tauri::async_runtime::spawn_blocking(move || {
        let picked = app.dialog().file()
            .add_filter("HGhub 备份", &["zip"])
            .set_file_name(&default_backup_name())
            .blocking_save_file();
        let Some(file) = picked else { return Ok(None); };
        let target = file.to_string();
        let mut handle = open_file(&app, &target, true)?;
        use std::io::Write;
        handle.write_all(&bytes).map_err(io_err)?;
        handle.flush().map_err(io_err)?;
        Ok(Some(target))
    })
    .await
    .map_err(|_| PluginError::internal("保存任务异常"))?
}

#[tauri::command]
pub async fn export_user_data(
    app: AppHandle,
    manager_state: tauri::State<'_, crate::plugins::PluginHost>,
    app_preferences: Value,
    app_sources: Value,
    tauri_local_preferences: Value,
) -> Result<Option<String>> {
    let hpp_dir = manager_state.root_dir();
    let bytes = tauri::async_runtime::spawn_blocking(move || {
        backup::build_archive(&hpp_dir, &app_preferences, &app_sources, &tauri_local_preferences)
    })
    .await
    .map_err(|_| PluginError::internal("导出任务异常"))??;
    write_zip_to_picked_location(app, bytes).await
}

#[tauri::command]
pub async fn pick_backup_zip(app: AppHandle) -> Result<Option<String>> {
    tauri::async_runtime::spawn_blocking(move || {
        let picked = app.dialog().file()
            .add_filter("HGhub 备份", &["zip"])
            .blocking_pick_file();
        Ok(picked.map(|f| f.to_string()))
    })
    .await
    .map_err(|_| PluginError::internal("文件选择任务异常"))?
}

#[tauri::command]
pub async fn import_user_data(
    app: AppHandle,
    manager_state: tauri::State<'_, crate::plugins::PluginHost>,
    location: String,
) -> Result<Value> {
    let hpp_dir = manager_state.root_dir();
    let manager = manager_state.manager(app.clone()).await?;
    let app_for_read = app.clone();
    let result = tauri::async_runtime::spawn_blocking(move || {
        let mut file = open_file(&app_for_read, &location, false)?;
        let mut bytes = Vec::new();
        use std::io::Read;
        file.by_ref().take(512 * 1024 * 1024 + 1).read_to_end(&mut bytes).map_err(io_err)?;
        let summary = tauri::async_runtime::block_on(backup::import_archive(&manager, &hpp_dir, &bytes))?;
        serde_json::to_value(summary).map_err(|e| PluginError::internal(e.to_string()))
    })
    .await
    .map_err(|_| PluginError::internal("导入任务异常"))??;
    manager_state.reload_from_disk(app).await?;
    Ok(result)
}
