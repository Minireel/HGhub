use super::*;
use std::path::Path;

fn disk_usage(root: &Path) -> Result<BTreeMap<String, u64>> {
    let mut sizes = BTreeMap::new();
    for entry in std::fs::read_dir(root)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        let mut size = 0;
        if kind.is_file() {
            size = entry.metadata()?.len();
        } else if kind.is_dir() {
            // HPP stores plugins and queued updates one level below its root.
            for file in std::fs::read_dir(entry.path())? {
                let file = file?;
                if file.file_type()?.is_file() {
                    size += file.metadata()?.len();
                }
            }
        }
        sizes.insert(entry.file_name().to_string_lossy().into_owned(), size);
    }
    Ok(sizes)
}

fn unlocked(episodes: &Value) -> Option<Value> {
    episodes
        .as_array()
        .unwrap()
        .iter()
        .find(|e| e["locked"] != true)
        .map(|e| e["id"].clone())
}

impl PluginManager {
    pub(crate) async fn local_data(&self, clear: bool) -> Result<Value> {
        let _mutation = self.mutation.lock().await;
        let installed: Vec<_> = self.plugins.read().await.values().cloned().collect();
        let mut plugins = Vec::new();
        let mut http = 0;
        let mut expired = 0;
        for plugin in installed {
            let p = plugin.lock().await;
            let bytes = p.network.response_bytes(clear);
            http += bytes;
            expired += p.store.expired_count(clear)?;
            plugins.push(json!({"id":p.entry.meta.id,"name":p.entry.meta.name,"http":bytes,"mature":p.entry.meta.mature}));
        }
        let root = self.root.clone();
        let sizes = tokio::task::spawn_blocking(move || disk_usage(&root))
            .await
            .map_err(|e| PluginError::internal(e.to_string()))??;
        for p in &mut plugins {
            p["disk"] = json!(sizes.get(p["id"].as_str().unwrap()).copied().unwrap_or(0));
        }
        Ok(
            json!({"disk":sizes.values().sum::<u64>(),"library":sizes.get("library.json").copied().unwrap_or(0),
          "plugins":plugins,"http":http,"expired":expired,"media":self.sessions.cache_bytes(clear)}),
        )
    }

    pub(crate) async fn self_test(
        self: &Arc<Self>,
        id: &str,
        input: &Value,
        request: &str,
    ) -> Result<Value> {
        let op = self.distribution.begin(request)?;
        let plugin = self.get(id).await?;
        let info = self.info_for(&*plugin.lock().await);
        let mut rows = Vec::new();
        if !info.enabled {
            return Ok(json!([{"name":"插件状态","status":"skip","detail":"插件已停用"}]));
        }
        if let Some(e) = info.error {
            return Ok(json!([{"name":"插件状态","status":"fail","detail":e.to_string()}]));
        }
        rows.push(json!({"name":"插件状态","status":"pass","detail":format!("已声明 {} 个方法",info.methods.len())}));
        let supports = |method: &str| info.methods.iter().any(|m| m == method);
        for (method, label) in [
            ("media.resolvePlayback", "点播"),
            ("live.resolve", "直播"),
            ("resolver.resolve", "解析器"),
        ] {
            if !supports(method) {
                continue;
            }
            let mut stage = label;
            let check = async {
                let call =
                    |method: &'static str, args| self.call(id, method, args, request.to_owned());
                let params = match method {
                    "resolver.resolve" => {
                        let Some(url) = input["url"].as_str().filter(|s| !s.is_empty()) else {
                            return Ok(("input", "请填写播放页地址".into()));
                        };
                        self.network(id).await?.target(url)?;
                        if !info
                            .meta
                            .matches
                            .iter()
                            .any(|p| crate::media::matches(p, url))
                        {
                            return Err(PluginError::invalid("播放页与解析器声明的站点不匹配"));
                        }
                        let playback =
                            call(method, json!({"url":url,"headers":{},"reason":"play"})).await?;
                        return Ok((
                            "pass",
                            format!(
                                "返回 {} 条有效流",
                                playback["streams"].as_array().unwrap().len()
                            ),
                        ));
                    }
                    "live.resolve" => {
                        let channel = if let Some(value) =
                            input["channelId"].as_str().filter(|s| !s.is_empty())
                        {
                            json!(value)
                        } else {
                            stage = "直播频道";
                            let mut args = json!({"limit":5});
                            if supports("live.getGroups") {
                                let groups = call("live.getGroups", json!({})).await?;
                                if !groups[0]["id"].is_null() {
                                    args["groupId"] = groups[0]["id"].clone();
                                }
                            }
                            let page = call("live.listChannels", args).await?;
                            page["items"][0]["id"].clone()
                        };
                        if channel.is_null() {
                            return Ok(("input", "未找到样本，请填写频道 ID".into()));
                        }
                        json!({"channelId":channel,"reason":"play"})
                    }
                    _ => {
                        stage = "点播样本";
                        let media = if let Some(value) =
                            input["mediaId"].as_str().filter(|s| !s.is_empty())
                        {
                            json!(value)
                        } else if supports("feed.list") {
                            call("feed.list", json!({"limit":1})).await?["items"][0]["id"].clone()
                        } else if supports("home.getSections") {
                            let page = call("home.getSections", json!({"limit":5})).await?;
                            page["items"]
                                .as_array()
                                .unwrap()
                                .iter()
                                .find_map(|s| s["items"][0]["id"].as_str())
                                .map_or(Value::Null, |id| json!(id))
                        } else if supports("catalog.getCategories") && supports("catalog.list") {
                            let categories = call("catalog.getCategories", json!({})).await?;
                            if categories[0]["id"].is_null() {
                                Value::Null
                            } else {
                                call(
                                    "catalog.list",
                                    json!({"categoryId":categories[0]["id"],"limit":1}),
                                )
                                .await?["items"][0]["id"]
                                    .clone()
                            }
                        } else {
                            Value::Null
                        };
                        if media.is_null() {
                            return Ok(("input", "请填写作品 ID".into()));
                        }
                        stage = "作品详情";
                        let detail = call("media.getDetail", json!({"id":media})).await?;
                        let lists = detail["playlists"].as_array().unwrap();
                        let mut sample = lists.iter().find_map(|list| {
                            unlocked(&list["episodes"]).map(|episode| (&list["id"], episode))
                        });
                        if sample.is_none() && supports("media.listEpisodes") {
                            if let Some(list) = lists.iter().find(|l| l["next"].is_string()) {
                                stage = "分集列表";
                                let page=call("media.listEpisodes",json!({
                                  "mediaId":media,"playlistId":list["id"],"cursor":list["next"],"limit":10
                                })).await?;
                                sample =
                                    unlocked(&page["items"]).map(|episode| (&list["id"], episode));
                            }
                        }
                        let Some((playlist, episode)) = sample else {
                            return Ok(("skip", "样本没有可用分集".into()));
                        };
                        json!({"mediaId":media,"playlistId":playlist,"episodeId":episode,"reason":"play"})
                    }
                };
                stage = label;
                let prepared = self
                    .prepare_content_selected(
                        id,
                        method,
                        params,
                        Default::default(),
                        request.to_owned(),
                    )
                    .await?;
                self.sessions.release(&prepared.session_id);
                Ok(("pass", format!("已准备 {} 媒体会话", prepared.format)))
            };
            let response: Result<(&str, String)> = tokio::select! {
                biased;
                _=op.cancel.cancelled()=>return Err(PluginError::cancelled()),
                result=check=>result,
            };
            let (status, detail) = match response {
                Ok(row) => row,
                Err(e) if e.code == "INTERACTION_REQUIRED" => ("input", e.message),
                Err(e) => ("fail", format!("{} · {}", e.code, e.message)),
            };
            rows.push(json!({"name":stage,"status":status,"detail":detail}));
        }
        if rows.len() == 1 {
            rows.push(
                json!({"name":"播放链路","status":"skip","detail":"未声明点播、直播或解析器能力"}),
            );
        }
        Ok(Value::Array(rows))
    }
}
