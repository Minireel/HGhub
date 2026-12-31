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
        let manager = Arc::new(PluginManager::open(root).map_err(|e| e.to_string())?);
        let media: Value = serde_json::from_str(&capabilities).map_err(|e| e.to_string())?;
        ipc::dispatch(&manager, "host.media.configure".into(), media)
            .await
            .map_err(|e| e.to_string())?;
        manager.initialize_enabled().await;
        Ok(Host { manager })
    }

    pub async fn dispatch(&self, action: String, params: String) -> Result<String, String> {
        let args = serde_json::from_str(&params).map_err(|e| e.to_string())?;
        let response = match ipc::dispatch(&self.manager, action, args).await {
            Ok(value) => json!({"value":value}),
            Err(error) => json!({"error":error}),
        };
        Ok(response.to_string())
    }
}
