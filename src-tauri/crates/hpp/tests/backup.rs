use hghub_hpp::{backup, PluginManager};
use serde_json::json;
use std::{io::Write, sync::Arc};
use zip::{write::SimpleFileOptions, ZipWriter};

const SOURCE: &str = include_str!("fixtures/synthetic.js");

fn zip(entries: &[(String, Vec<u8>)]) -> Vec<u8> {
    let mut out = Vec::new();
    {
        let mut w = ZipWriter::new(std::io::Cursor::new(&mut out));
        let opt = SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
        for (name, data) in entries {
            w.start_file(name, opt).unwrap();
            w.write_all(data).unwrap();
        }
        w.finish().unwrap();
    }
    out
}

#[tokio::test]
async fn tauri_export_excludes_secrets_and_flutter_backup_imports_cleanly() {
    let src_dir = tempfile::tempdir().unwrap();
    let src_hpp = src_dir.path().join("hpp");
    let src_mgr = PluginManager::open(src_hpp.clone()).unwrap();
    src_mgr.import_code(SOURCE.to_string(), None, false).await.unwrap();
    std::fs::write(src_hpp.join("cookies.json"), b"{\"secret\":\"cookie-value\"}").unwrap();
    std::fs::write(src_hpp.join("fixture.source/storage.json"), b"{\"token\":\"storage-secret\"}").unwrap();
    std::fs::create_dir_all(src_hpp.join(".updates")).unwrap();
    std::fs::write(src_hpp.join(".updates/pending.json"), b"{\"candidate\":1}").unwrap();
    std::fs::write(src_hpp.join("library.json"), br#"{"entries":{},"progress":{}}"#).unwrap();
    std::fs::write(src_hpp.join("updates.json"), br#"{"policy":{"checkOnStartup":true,"autoInstall":false},"subscriptions":[],"items":{"x":{"id":"x"}}}"#).unwrap();

    let archive_bytes = backup::build_archive(&src_hpp, &json!({"theme":"dark"}), &json!({}), &json!({"hpp.theme":"\"dark\""})).unwrap();
    let mut za = zip::ZipArchive::new(std::io::Cursor::new(&archive_bytes)).unwrap();
    let names: Vec<String> = (0..za.len()).map(|i| za.by_index(i).unwrap().name().to_string()).collect();
    assert!(names.contains(&"app/tauri-local-preferences.json".into()));
    assert!(names.contains(&"app/preferences.json".into()));
    assert!(names.contains(&"hpp/plugins/fixture.source/plugin.js".into()));
    assert!(names.iter().all(|n| !n.contains("cookie") && !n.contains("storage.json") && !n.contains(".updates")));
    // updates.json is exported for subscriptions/policy, but temporary queue items are stripped.
    let mut updates_zip = zip::ZipArchive::new(std::io::Cursor::new(&archive_bytes)).unwrap();
    let mut updates_content = String::new();
    std::io::Read::read_to_string(&mut updates_zip.by_name("hpp/updates.json").unwrap(), &mut updates_content).unwrap();
    assert!(!updates_content.contains("\"x\""));
    assert!(names.contains(&"hpp/index.json".into()));
    drop(updates_zip);
    drop(za);
    drop(src_mgr);

    let manifest = json!({
        "format": "hghub-backup", "version": 1, "sourcePlatform": "flutter",
        "createdAt": "2027-01-02T00:00:00.000Z",
        "files": ["hpp/index.json", "hpp/library.json", "hpp/resolver-preferences.json", "hpp/plugins/fixture.source/plugin.js", "app/preferences.json"]
    });
    let prefs: serde_json::Value = serde_json::from_str(r#"{"theme":"dark","start":2,"home":{"mode":"单选","ids":["fixture.source"]},"columns":5}"#).unwrap();
    let flutter_zip = zip(&[
        ("manifest.json".into(), serde_json::to_vec(&manifest).unwrap()),
        ("hpp/index.json".into(), serde_json::to_vec(&json!([{
            "meta": {"id":"fixture.source","name":"Test","version":"1.0.0","protocol":1},
            "enabled": true, "settings": {"label": "恢复的标签"}
        }])).unwrap()),
        ("hpp/library.json".into(), br#"{"entries":{},"progress":{}}"#.to_vec()),
        ("hpp/resolver-preferences.json".into(), br#"{"example.com":"fixture.source"}"#.to_vec()),
        ("hpp/plugins/fixture.source/plugin.js".into(), SOURCE.as_bytes().to_vec()),
        ("app/preferences.json".into(), serde_json::to_vec(&prefs).unwrap()),
    ]);

    let dst_dir = tempfile::tempdir().unwrap();
    let dst_hpp = dst_dir.path().join("hpp");
    let dst_mgr = Arc::new(PluginManager::open(dst_hpp.clone()).unwrap());
    std::fs::write(dst_hpp.join("cookies.json"), b"{\"keep\":\"me\"}").unwrap();
    let summary = backup::import_archive(&dst_mgr, &dst_hpp, &flutter_zip).await.unwrap();
    assert_eq!(summary.source_platform, "flutter");
    assert_eq!(summary.plugin_count, 1);
    drop(dst_mgr);
    let reopened = PluginManager::open(dst_hpp.clone()).unwrap();
    let list = reopened.list().await;
    assert_eq!(list.len(), 1);
    assert_eq!(list[0].meta.id, "fixture.source");
    assert!(list[0].enabled);
    let info_settings = reopened.settings_get("fixture.source").await.unwrap();
    assert_eq!(info_settings["label"], "恢复的标签");
    assert_eq!(std::fs::read_to_string(dst_hpp.join("cookies.json")).unwrap(), "{\"keep\":\"me\"}");
    assert!(!dst_hpp.join("fixture.source/storage.json").exists());
}
