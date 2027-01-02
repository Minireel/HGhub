use flutter_rust_bridge::frb;
use hghub_hpp::{ipc, proxy, PluginManager};
use serde_json::{json, Value};
use std::{path::PathBuf, sync::Arc};

#[frb(opaque)]
pub struct Host {
    manager: Arc<PluginManager>,
}

impl Host {
    pub async fn open(directory: String, capabilities: String) -> Result<Host, String> {
        let root = PathBuf::from(directory);
        std::fs::create_dir_all(&root).map_err(|e| e.to_string())?;
        proxy::bind(&root);
        hghub_hpp::network_policy::bind_security(&root);
        let manager = PluginManager::open(root).map_err(|e| e.to_string())?;
        #[cfg(windows)]
        let manager = match crate::windows_login::WindowsLogin::detect() {
            Some(provider) => manager.with_web_login(Arc::new(provider)),
            None => manager,
        };
        #[cfg(target_os = "android")]
        let manager = if crate::android::login_supported() {
            manager.with_web_login(Arc::new(crate::android::AndroidLogin))
        } else {
            manager
        };
        let manager = Arc::new(manager);
        let media: Value = serde_json::from_str(&capabilities).map_err(|e| e.to_string())?;
        ipc::dispatch(&manager, "host.media.configure".into(), media)
            .await
            .map_err(|e| e.to_string())?;
        manager.initialize_enabled().await;
        Ok(Host { manager })
    }

    pub async fn dispatch(&self, action: String, params: String) -> Result<String, String> {
        let args: Value = serde_json::from_str(&params).map_err(|e| e.to_string())?;
        if action == "security.get" {
            return Ok(json!({"value":hghub_hpp::network_policy::strict_security()}).to_string());
        }
        if action == "security.set" {
            let strict = args["strict"].as_bool().ok_or("缺少严格安全模式设置")?;
            hghub_hpp::network_policy::set_strict_security(strict)?;
            return Ok(json!({"value":strict}).to_string());
        }
        let response = match ipc::dispatch(&self.manager, action, args).await {
            Ok(value) => json!({"value":value}),
            Err(error) => json!({"error":error}),
        };
        Ok(response.to_string())
    }
}
