//! Host-owned library, independent of plugin storage and installation lifetime.
use crate::{
    model,
    store::{atomic_write, now},
    PluginError, Result,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

const FLUSH_DEBOUNCE: Duration = Duration::from_secs(5);
const MAX_RETRY_BACKOFF: Duration = Duration::from_secs(30);

#[derive(Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct Data {
    entries: BTreeMap<String, Value>,
    progress: BTreeMap<String, Value>,
    #[serde(default)]
    associations: BTreeMap<String, BTreeSet<String>>,
}
struct LibraryState {
    data: Data,
    generation: u64,
    flushed_generation: u64,
    last_flush: Instant,
}
struct LibraryInner {
    path: PathBuf,
    /// Strict lock order: always acquire `write_lock` before `state` when committing to disk.
    write_lock: Mutex<()>,
    state: Mutex<LibraryState>,
    flush_scheduled: AtomicBool,
}
pub struct Library {
    inner: Arc<LibraryInner>,
}
fn key(parts: &[&str]) -> String {
    serde_json::to_string(parts).unwrap()
}
fn ident<'a>(v: &'a Value, k: &str) -> Result<&'a str> {
    v[k].as_str()
        .filter(|s| !s.is_empty() && s.len() <= 256)
        .ok_or_else(|| PluginError::invalid(format!("{k} 标识无效")))
}
fn flag(v: &Value, k: &str) -> Result<Option<bool>> {
    v.get(k)
        .map(|v| {
            v.as_bool()
                .ok_or_else(|| PluginError::invalid(format!("{k} 必须为布尔值")))
        })
        .transpose()
}
fn progress_key(p: &Value) -> Result<String> {
    let playlist = if p.get("playlistId").is_some() {
        Some(ident(p, "playlistId")?)
    } else {
        None
    };
    Ok(serde_json::to_string(&json!([
        ident(p, "pluginId")?,
        ident(p, "mediaId")?,
        playlist,
        ident(p, "episodeId")?
    ]))
    .unwrap())
}
impl LibraryInner {
    fn is_dirty(&self) -> bool {
        self.state
            .lock()
            .map(|s| s.generation > s.flushed_generation)
            .unwrap_or(false)
    }
    fn flush_now(&self) -> Result<()> {
        let _write = self
            .write_lock
            .lock()
            .map_err(|_| PluginError::internal("片库写入锁不可用"))?;
        let (snapshot, target_gen) = {
            let state = self
                .state
                .lock()
                .map_err(|_| PluginError::internal("片库锁不可用"))?;
            if state.generation <= state.flushed_generation {
                return Ok(());
            }
            let bytes = serde_json::to_vec(&state.data)
                .map_err(|_| PluginError::internal("无法序列化片库"))?;
            (bytes, state.generation)
        };
        atomic_write(&self.path, &snapshot)?;
        let mut state = self
            .state
            .lock()
            .map_err(|_| PluginError::internal("片库锁不可用"))?;
        if target_gen > state.flushed_generation {
            state.flushed_generation = target_gen;
        }
        state.last_flush = Instant::now();
        Ok(())
    }
    fn spawn_flush_timer(self: &Arc<Self>, delay: Duration) {
        if self
            .flush_scheduled
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return;
        }
        if let Ok(handle) = tokio::runtime::Handle::try_current() {
            let inner = self.clone();
            handle.spawn(async move {
                let mut wait = delay;
                loop {
                    tokio::time::sleep(wait).await;
                    let worker = inner.clone();
                    let res = tokio::task::spawn_blocking(move || worker.flush_now())
                        .await
                        .unwrap_or_else(|_| Err(PluginError::internal("片库后台刷新失败")));
                    match res {
                        Ok(()) => {
                            inner.flush_scheduled.store(false, Ordering::Release);
                            if inner.is_dirty() {
                                inner.spawn_flush_timer(FLUSH_DEBOUNCE);
                            }
                            break;
                        }
                        Err(_) => {
                            if !inner.is_dirty() {
                                inner.flush_scheduled.store(false, Ordering::Release);
                                break;
                            }
                            wait = (wait * 2).min(MAX_RETRY_BACKOFF);
                        }
                    }
                }
            });
        } else {
            self.flush_scheduled.store(false, Ordering::Release);
        }
    }
    fn schedule_flush(self: &Arc<Self>, flush_immediately: bool) -> Result<()> {
        if flush_immediately {
            if let Err(err) = self.flush_now() {
                self.spawn_flush_timer(FLUSH_DEBOUNCE);
                return Err(err);
            }
            if self.is_dirty() {
                self.spawn_flush_timer(FLUSH_DEBOUNCE);
            }
            return Ok(());
        }
        self.spawn_flush_timer(FLUSH_DEBOUNCE);
        Ok(())
    }
}
impl Drop for Library {
    fn drop(&mut self) {
        let _ = self.inner.flush_now();
    }
}
impl Library {
    pub fn open(path: PathBuf) -> Result<Self> {
        let data = if path.exists() {
            serde_json::from_slice(&std::fs::read(&path)?)
                .map_err(|_| PluginError::internal("本地片库损坏，原文件已保留"))?
        } else {
            Data::default()
        };
        Ok(Self {
            inner: Arc::new(LibraryInner {
                path,
                write_lock: Mutex::new(()),
                state: Mutex::new(LibraryState {
                    data,
                    generation: 0,
                    flushed_generation: 0,
                    last_flush: Instant::now() - FLUSH_DEBOUNCE,
                }),
                flush_scheduled: AtomicBool::new(false),
            }),
        })
    }
    pub fn flush(&self) -> Result<()> {
        self.inner.flush_now()
    }
    pub fn operation(&self, action: &str, p: &Value) -> Result<Value> {
        // Zero-copy read fast path: never clone the full 120KB+ library on queries.
        match action {
            "list" => {
                let lock = self
                    .inner
                    .state
                    .lock()
                    .map_err(|_| PluginError::internal("片库锁不可用"))?;
                return Ok(json!(lock.data.entries.values().collect::<Vec<_>>()));
            }
            "get" => {
                let k = key(&[ident(p, "pluginId")?, ident(p, "mediaId")?]);
                let lock = self
                    .inner
                    .state
                    .lock()
                    .map_err(|_| PluginError::internal("片库锁不可用"))?;
                return Ok(lock.data.entries.get(&k).cloned().unwrap_or(Value::Null));
            }
            "sources.get" => {
                let k = key(&[ident(p, "pluginId")?, ident(p, "mediaId")?]);
                let lock = self
                    .inner
                    .state
                    .lock()
                    .map_err(|_| PluginError::internal("片库锁不可用"))?;
                return Ok(json!(lock
                    .data
                    .associations
                    .get(&k)
                    .into_iter()
                    .flatten()
                    .filter(|other| **other != k)
                    .filter_map(|other| lock.data.entries.get(other))
                    .collect::<Vec<_>>()));
            }
            "progress.get" => {
                let pk = progress_key(p)?;
                let lock = self
                    .inner
                    .state
                    .lock()
                    .map_err(|_| PluginError::internal("片库锁不可用"))?;
                return Ok(lock.data.progress.get(&pk).cloned().unwrap_or(Value::Null));
            }
            "flush" => {
                self.flush()?;
                return Ok(Value::Null);
            }
            _ => {}
        }

        // Write path: debounced progress updates never block on write_lock; critical writes
        // serialize with flush_now via write_lock so an older flush can never overwrite newer data.
        match action {
            "progress.set" => {
                let plugin = ident(p, "pluginId")?;
                let media = ident(p, "mediaId")?;
                let playlist = if p.get("playlistId").is_some() {
                    Some(ident(p, "playlistId")?)
                } else {
                    None
                };
                let episode = ident(p, "episodeId")?;
                for field in ["positionSec", "durationSec"] {
                    if (field == "positionSec" || p.get(field).is_some())
                        && !p[field].as_f64().is_some_and(|n| n.is_finite() && n >= 0.0)
                    {
                        return Err(PluginError::invalid(format!("{field} 必须为非负秒数")));
                    }
                }
                let k = key(&[plugin, media]);
                let pk = progress_key(p)?;
                let mut progress = json!({"pluginId":plugin,"mediaId":media,"episodeId":episode,"positionSec":p["positionSec"],"at":now()});
                if let Some(playlist) = playlist {
                    progress["playlistId"] = json!(playlist);
                }
                if let Some(v) = p.get("durationSec") {
                    progress["durationSec"] = v.clone();
                }
                let flush_immediately = {
                    let mut lock = self
                        .inner
                        .state
                        .lock()
                        .map_err(|_| PluginError::internal("片库锁不可用"))?;
                    if let Some(e) = lock.data.entries.get_mut(&k) {
                        e["lastProgress"] = progress.clone();
                        e["updatedAt"] = json!(now());
                    } else {
                        return Err(PluginError::invalid("请先保存片库条目"));
                    }
                    lock.data.progress.insert(pk, progress.clone());
                    lock.generation += 1;
                    lock.last_flush.elapsed() >= FLUSH_DEBOUNCE
                };
                self.inner.schedule_flush(flush_immediately)?;
                Ok(progress)
            }
            "put" => {
                let plugin = ident(p, "pluginId")?;
                let item = model::media_item(p["item"].clone(), true)
                    .map_err(|_| PluginError::invalid("片库条目无效"))?;
                let id = ident(&item, "id")?;
                let fav = flag(p, "favorite")?;
                let track = flag(p, "tracking")?;
                let latest = if let Some(v) = p.get("latestLabel") {
                    Some(
                        v.as_str()
                            .ok_or_else(|| PluginError::invalid("latestLabel 必须为文本"))?
                            .chars()
                            .take(200)
                            .collect::<String>(),
                    )
                } else {
                    None
                };
                let k = key(&[plugin, id]);
                let _write = self
                    .inner
                    .write_lock
                    .lock()
                    .map_err(|_| PluginError::internal("片库写入锁不可用"))?;
                let (entry, debounced_flush) = {
                    let mut lock = self
                        .inner
                        .state
                        .lock()
                        .map_err(|_| PluginError::internal("片库锁不可用"))?;
                    let existed = lock.data.entries.contains_key(&k);
                    let mut entry = lock.data.entries.get(&k).cloned().unwrap_or_else(|| {
                        json!({"pluginId":plugin,"mediaId":id,"favorite":false,"tracking":false,"updatedAt":now()})
                    });
                    entry["item"] = item;
                    entry["updatedAt"] = json!(now());
                    if let Some(value) = fav {
                        entry["favorite"] = json!(value);
                    }
                    if let Some(value) = track {
                        entry["tracking"] = json!(value);
                    }
                    if let Some(label) = latest.as_ref() {
                        entry["latestLabel"] = json!(label);
                    }
                    let critical =
                        !existed || fav.is_some() || track.is_some() || latest.is_some();
                    if critical {
                        let mut next = lock.data.clone();
                        next.entries.insert(k, entry.clone());
                        atomic_write(&self.inner.path, &serde_json::to_vec(&next).unwrap())?;
                        lock.data = next;
                        lock.generation += 1;
                        lock.flushed_generation = lock.generation;
                        lock.last_flush = Instant::now();
                        (entry, None)
                    } else {
                        lock.data.entries.insert(k, entry.clone());
                        lock.generation += 1;
                        (entry, Some(lock.last_flush.elapsed() >= FLUSH_DEBOUNCE))
                    }
                };
                drop(_write);
                if let Some(flush_immediately) = debounced_flush {
                    self.inner.schedule_flush(flush_immediately)?;
                }
                Ok(entry)
            }
            "sources.link" | "history.clear" | "history.remove" => {
                let _write = self
                    .inner
                    .write_lock
                    .lock()
                    .map_err(|_| PluginError::internal("片库写入锁不可用"))?;
                let mut lock = self
                    .inner
                    .state
                    .lock()
                    .map_err(|_| PluginError::internal("片库锁不可用"))?;
                let mut data = lock.data.clone();
                let out = match action {
                    "sources.link" => {
                        let pair = ["from", "to"].map(|side| -> Result<(String, &str, Value)> {
                            let plugin = ident(&p[side], "pluginId")?;
                            let item = model::media_item(p[side]["item"].clone(), true)
                                .map_err(|_| PluginError::invalid(format!("{side} 片库条目无效")))?;
                            let k = key(&[plugin, ident(&item, "id")?]);
                            Ok((k, plugin, item))
                        });
                        let [from, to] = pair;
                        let from = from?;
                        let to = to?;
                        if from.0 == to.0 {
                            return Err(PluginError::invalid("不能关联同一个来源条目"));
                        }
                        let mut group = BTreeSet::from([from.0.clone(), to.0.clone()]);
                        for k in [&from.0, &to.0] {
                            if let Some(existing) = data.associations.get(k) {
                                group.extend(existing.iter().cloned());
                            }
                        }
                        for (k, plugin, item) in [from, to] {
                            let entry = data.entries.entry(k).or_insert_with(|| json!({
                                "pluginId":plugin,"mediaId":item["id"],"favorite":false,"tracking":false,"updatedAt":now()
                            }));
                            entry["item"] = item;
                        }
                        for k in &group {
                            data.associations.insert(k.clone(), group.clone());
                        }
                        Value::Null
                    }
                    "history.clear" => {
                        data.progress.clear();
                        for e in data.entries.values_mut() {
                            e.as_object_mut().unwrap().remove("lastProgress");
                        }
                        Value::Null
                    }
                    "history.remove" => {
                        let items = p["items"]
                            .as_array()
                            .ok_or_else(|| PluginError::invalid("items 必须为作品数组"))?;
                        if items.is_empty() || items.len() > 500 {
                            return Err(PluginError::invalid("一次选择 1–500 部作品"));
                        }
                        let selected = items
                            .iter()
                            .map(|item| Ok(key(&[ident(item, "pluginId")?, ident(item, "mediaId")?])))
                            .collect::<Result<BTreeSet<_>>>()?;
                        data.progress.retain(|_, progress| {
                            !selected.contains(&key(&[
                                progress["pluginId"].as_str().unwrap(),
                                progress["mediaId"].as_str().unwrap(),
                            ]))
                        });
                        for k in selected {
                            if let Some(entry) = data.entries.get_mut(&k) {
                                entry.as_object_mut().unwrap().remove("lastProgress");
                            }
                        }
                        Value::Null
                    }
                    _ => unreachable!(),
                };
                atomic_write(&self.inner.path, &serde_json::to_vec(&data).unwrap())?;
                lock.data = data;
                lock.generation += 1;
                lock.flushed_generation = lock.generation;
                lock.last_flush = Instant::now();
                Ok(out)
            }
            _ => Err(PluginError::new("UNSUPPORTED", "未知片库操作")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn concurrent_flush_and_critical_put_never_loses_writes() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("library.json");
        let lib = Arc::new(Library::open(path.clone()).unwrap());
        lib.operation(
            "put",
            &json!({"pluginId":"p","item":{"id":"m1","title":"One"}}),
        )
        .unwrap();
        // Force a routine progress update and concurrent critical favorite writes.
        let lib_a = lib.clone();
        let lib_b = lib.clone();
        let t1 = std::thread::spawn(move || {
            for i in 0..30 {
                let _ = lib_a.operation(
                    "progress.set",
                    &json!({"pluginId":"p","mediaId":"m1","episodeId":"e1","positionSec": i as f64}),
                );
                let _ = lib_a.flush();
            }
        });
        let t2 = std::thread::spawn(move || {
            for i in 0..20 {
                lib_b
                    .operation(
                        "put",
                        &json!({"pluginId":"p","item":{"id":format!("fav-{i}"),"title":"Fav"},"favorite":true}),
                    )
                    .unwrap();
            }
        });
        t1.join().unwrap();
        t2.join().unwrap();
        lib.flush().unwrap();

        let reopened = Library::open(path).unwrap();
        let list = reopened.operation("list", &json!({})).unwrap();
        assert_eq!(list.as_array().unwrap().len(), 21);
    }
}
