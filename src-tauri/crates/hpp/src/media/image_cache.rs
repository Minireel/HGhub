//! Content-addressed cover image disk LRU cache (256 MB cap) served on a dedicated
//! loopback port isolated from media playback.
//!
//! Only unauthenticated public images (no cookies/web-login session, only safe
//! non-credential request headers, and upstream response permitted by Cache-Control/Vary)
//! are persisted on disk. Entries are strictly isolated per `plugin_id` and gated by an
//! explicit in-memory registration table so unregistered hashes always return 404.
use super::*;
use axum::body::Bytes;
use axum::extract::Path as AxumPath;
use axum::http::HeaderValue;
use sha2::{Digest, Sha256};
use std::{
    path::{Path as FsPath, PathBuf},
    time::{Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::watch;

const MAX_DISK_BYTES: u64 = 256 * 1024 * 1024;
const MAX_REGISTRY_ENTRIES: usize = 4096;
const PRUNE_INTERVAL: Duration = Duration::from_secs(30);
const DEFAULT_CACHE_TTL_SECS: u64 = 24 * 60 * 60;
const MAX_CACHE_TTL_SECS: u64 = 7 * 24 * 60 * 60;
const PRUNE_RECENT_GRACE: Duration = Duration::from_secs(60);
const DISK_MAGIC: &[u8; 5] = b"HGIC\x01";

#[derive(Clone)]
pub(super) struct RegisteredImage {
    pub resource: Resource,
    pub network: Arc<Network>,
    pub revision: String,
    pub last_access: Instant,
}

#[derive(Clone)]
struct CachedImage {
    data: Bytes,
    content_type: String,
    expires_at_secs: u64,
    disk_cacheable: bool,
}

type InflightKey = (String, String, String);

pub(super) struct ImageCache {
    registered: Mutex<HashMap<(String, String), RegisteredImage>>,
    inflight: Mutex<HashMap<InflightKey, watch::Receiver<Option<Result<CachedImage>>>>>,
    plugin_cancels: Mutex<HashMap<String, CancellationToken>>,
    plugin_disk_locks: Mutex<HashMap<String, Arc<tokio::sync::Mutex<()>>>>,
    last_prune: Mutex<Instant>,
}

impl Default for ImageCache {
    fn default() -> Self {
        Self {
            registered: Default::default(),
            inflight: Default::default(),
            plugin_cancels: Default::default(),
            plugin_disk_locks: Default::default(),
            last_prune: Mutex::new(Instant::now() - PRUNE_INTERVAL),
        }
    }
}

fn unix_now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Only strip well-known CDN request-signing query parameters that authenticate a
/// short-lived download URL for an otherwise immutable path. Never strip generic
/// semantic or bearer parameters like `token`, `ts`, `policy`, or `sig`.
fn is_cdn_signature_param(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    matches!(
        lower.as_str(),
        "auth_key"
            | "authkey"
            | "x-amz-signature"
            | "x-amz-date"
            | "x-amz-expires"
            | "x-amz-credential"
            | "x-amz-signedheaders"
            | "x-amz-algorithm"
            | "x-amz-security-token"
            | "x-oss-signature"
            | "x-oss-expires"
            | "x-oss-accesskeyid"
            | "x-oss-security-token"
            | "q-key-time"
            | "q-sign-time"
            | "q-ak"
            | "q-url-param-list"
            | "q-header-list"
            | "q-sign-algorithm"
            | "q-signature"
            | "x-cos-security-token"
    )
}

/// Parameters that indicate a bearer/session credential in the query string:
/// refuse public disk caching so time-limited credentialed assets are never persisted.
fn is_credential_query_param(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    matches!(
        lower.as_str(),
        "token"
            | "access_token"
            | "access-token"
            | "auth"
            | "session"
            | "session_id"
            | "apikey"
            | "api_key"
            | "x-api-key"
            | "jwt"
            | "bearer"
            | "secret"
            | "password"
    )
}

fn is_safe_public_header(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    matches!(
        lower.as_str(),
        "accept" | "accept-language" | "referer" | "origin" | "user-agent"
    ) || lower.starts_with("sec-fetch-")
        || lower.starts_with("sec-ch-")
}

/// Canonicalize an image URL by removing fragments and CDN signing query params while
/// sorting remaining semantic query parameters deterministically.
pub(super) fn canonical_image_url(raw: &str) -> Option<String> {
    let mut url = url::Url::parse(raw).ok()?;
    url.set_fragment(None);
    let mut kept: Vec<(String, String)> = url
        .query_pairs()
        .filter(|(k, _)| !is_cdn_signature_param(k))
        .map(|(k, v)| (k.into_owned(), v.into_owned()))
        .collect();
    url.set_query(None);
    if !kept.is_empty() {
        // Stable sort by parameter name preserves the relative order of repeated keys.
        kept.sort_by(|a, b| a.0.cmp(&b.0));
        let mut pairs = url.query_pairs_mut();
        for (k, v) in kept {
            pairs.append_pair(&k, &v);
        }
    }
    Some(url.to_string())
}

pub(super) fn content_hash(
    plugin_id: &str,
    canonical_url: &str,
    headers: &Value,
    transform: &Value,
) -> String {
    let transform_str = serde_json::to_string(transform).unwrap_or_default();
    let mut hasher = Sha256::new();
    hasher.update(plugin_id.as_bytes());
    hasher.update(b"\0");
    hasher.update(canonical_url.as_bytes());
    hasher.update(b"\0");
    if let Some(obj) = headers.as_object() {
        let mut norm: Vec<(String, &str)> = obj
            .iter()
            .filter_map(|(k, v)| {
                let lower = k.to_ascii_lowercase();
                is_safe_public_header(&lower)
                    .then(|| v.as_str().map(|s| (lower, s)))
                    .flatten()
            })
            .collect();
        norm.sort();
        for (k, v) in norm {
            hasher.update(k.as_bytes());
            hasher.update(b"=");
            hasher.update(v.as_bytes());
            hasher.update(b"\0");
        }
    }
    hasher.update(transform_str.as_bytes());
    format!("{:x}", hasher.finalize())
}

fn safe_plugin_dir(plugin_id: &str) -> String {
    format!("{:x}", Sha256::digest(plugin_id.as_bytes()))
}

fn is_valid_hex64(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

fn disk_path(root: &FsPath, plugin_id: &str, hash: &str) -> PathBuf {
    root.join(".image-cache")
        .join(safe_plugin_dir(plugin_id))
        .join(&hash[..2])
        .join(format!("{hash}.cache"))
}

pub(super) fn is_public_cacheable(network: &Network, r: &Resource) -> bool {
    let Ok(url) = url::Url::parse(&r.url) else {
        return false;
    };
    if url.query_pairs().any(|(k, _)| is_credential_query_param(&k)) {
        return false;
    }
    if let Some(obj) = r.headers.as_object() {
        if obj.keys().any(|k| !is_safe_public_header(k)) {
            return false;
        }
    }
    if network.has_credentials_for(&url) {
        return false;
    }
    true
}

fn parse_imf_fixdate(raw: &str) -> Option<u64> {
    // Parse IMF-fixdate: "Sun, 06 Nov 1994 08:49:37 GMT"
    let s = raw.trim();
    let (_, rest) = s.split_once(',')?;
    let parts: Vec<&str> = rest.split_whitespace().collect();
    if parts.len() != 5 || !parts[4].eq_ignore_ascii_case("GMT") {
        return None;
    }
    let day: i64 = parts[0].parse().ok()?;
    let month: i64 = match parts[1] {
        "Jan" => 1,
        "Feb" => 2,
        "Mar" => 3,
        "Apr" => 4,
        "May" => 5,
        "Jun" => 6,
        "Jul" => 7,
        "Aug" => 8,
        "Sep" => 9,
        "Oct" => 10,
        "Nov" => 11,
        "Dec" => 12,
        _ => return None,
    };
    let year: i64 = parts[2].parse().ok()?;
    let mut hms = parts[3].split(':');
    let hour: i64 = hms.next()?.parse().ok()?;
    let min: i64 = hms.next()?.parse().ok()?;
    let sec: i64 = hms.next()?.parse().ok()?;
    if hms.next().is_some()
        || !(1..=31).contains(&day)
        || !(1970..=9999).contains(&year)
        || !(0..=23).contains(&hour)
        || !(0..=59).contains(&min)
        || !(0..=60).contains(&sec)
    {
        return None;
    }
    // Howard Hinnant's civil-from-days inverse (days since 1970-01-01).
    let y = year - i64::from(month <= 2);
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = month + if month > 2 { -3 } else { 9 };
    let doy = (153 * mp + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    if days < 0 {
        return None;
    }
    let secs = days * 86_400 + hour * 3_600 + min * 60 + sec;
    u64::try_from(secs).ok()
}

/// Evaluate all upstream `Cache-Control`, `Vary`, `Age`, and `Expires` headers to
/// determine disk persistence eligibility and remaining TTL relative to `received_at_secs`.
/// Fails closed (returns `None`) on non-UTF8 security-relevant headers or any `no-store`.
fn cache_ttl_from_response(
    headers: &reqwest::header::HeaderMap,
    received_at_secs: u64,
) -> Option<u64> {
    for raw in headers.get_all("vary") {
        let vary = raw.to_str().ok()?;
        for field in vary.split(',').map(|s| s.trim().to_ascii_lowercase()) {
            if field == "*" || field == "cookie" || field == "authorization" {
                return None;
            }
        }
    }
    for raw in headers.get_all("pragma") {
        let pragma = raw.to_str().ok()?;
        if pragma
            .split(',')
            .any(|s| s.trim().eq_ignore_ascii_case("no-cache"))
        {
            return None;
        }
    }
    let mut max_age: Option<u64> = None;
    for raw in headers.get_all("cache-control") {
        let cc = raw.to_str().ok()?;
        for directive in cc.split(',').map(|s| s.trim().to_ascii_lowercase()) {
            if directive == "no-store"
                || directive == "private"
                || directive.starts_with("private=")
                || directive == "no-cache"
                || directive.starts_with("no-cache=")
            {
                return None;
            }
            if let Some(raw_secs) = directive.strip_prefix("max-age=") {
                let secs = raw_secs.trim_matches('"').parse::<u64>().ok()?;
                if secs == 0 {
                    return None;
                }
                max_age = Some(max_age.map_or(secs, |prev| prev.min(secs)));
            }
        }
    }
    let age_secs = headers
        .get("age")
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.trim().parse::<u64>().ok())
        .unwrap_or(0);
    let base_ttl = if let Some(ma) = max_age {
        ma
    } else if let Some(exp_raw) = headers.get("expires") {
        // RFC 9111 Section 5.3: invalid Expires (e.g. "0" or "-1") represents a past date.
        let exp_str = exp_raw.to_str().ok()?;
        let exp_secs = parse_imf_fixdate(exp_str)?;
        let origin_now = headers
            .get("date")
            .and_then(|v| v.to_str().ok())
            .and_then(parse_imf_fixdate)
            .unwrap_or(received_at_secs);
        exp_secs.checked_sub(origin_now)?
    } else {
        DEFAULT_CACHE_TTL_SECS
    };
    let remaining = base_ttl.saturating_sub(age_secs);
    if remaining == 0 {
        return None;
    }
    Some(remaining.min(MAX_CACHE_TTL_SECS))
}

impl ImageCache {
    fn plugin_token(&self, plugin_id: &str) -> CancellationToken {
        let mut map = self.plugin_cancels.lock().unwrap();
        map.entry(plugin_id.to_string())
            .or_insert_with(CancellationToken::new)
            .clone()
    }

    fn plugin_disk_lock(&self, plugin_id: &str) -> Arc<tokio::sync::Mutex<()>> {
        let mut map = self.plugin_disk_locks.lock().unwrap();
        map.entry(plugin_id.to_string())
            .or_insert_with(|| Arc::new(tokio::sync::Mutex::new(())))
            .clone()
    }

    pub(super) fn register(
        &self,
        plugin_id: &str,
        resource: Resource,
        network: Arc<Network>,
        revision: String,
    ) -> Option<String> {
        if !is_public_cacheable(&network, &resource) {
            return None;
        }
        let canonical = canonical_image_url(&resource.url)?;
        let transform = resource.transforms.get("image").unwrap_or(&Value::Null);
        let hash = content_hash(plugin_id, &canonical, &resource.headers, transform);
        let key = (plugin_id.to_string(), hash.clone());
        let mut reg = self.registered.lock().unwrap();
        if reg.len() >= MAX_REGISTRY_ENTRIES && !reg.contains_key(&key) {
            let mut entries: Vec<_> = reg
                .iter()
                .map(|(k, v)| (k.clone(), v.last_access))
                .collect();
            entries.sort_by_key(|(_, at)| *at);
            for (old_k, _) in entries.into_iter().take(MAX_REGISTRY_ENTRIES / 10) {
                reg.remove(&old_k);
            }
        }
        reg.insert(
            key,
            RegisteredImage {
                resource,
                network,
                revision,
                last_access: Instant::now(),
            },
        );
        Some(hash)
    }

    pub(super) fn release_plugin(&self, plugin_id: &str) {
        if let Some(tok) = self.plugin_cancels.lock().unwrap().remove(plugin_id) {
            tok.cancel();
        }
        self.registered
            .lock()
            .unwrap()
            .retain(|(pid, _), _| pid != plugin_id);
        self.inflight
            .lock()
            .unwrap()
            .retain(|(pid, _, _), _| pid != plugin_id);
    }

    pub(super) async fn remove_plugin_disk(&self, root: &FsPath, plugin_id: &str) {
        self.release_plugin(plugin_id);
        let lock = self.plugin_disk_lock(plugin_id);
        let _guard = lock.lock().await;
        let dir = root.join(".image-cache").join(safe_plugin_dir(plugin_id));
        let _ = tokio::task::spawn_blocking(move || std::fs::remove_dir_all(dir)).await;
    }

    fn maybe_spawn_prune(&self, root: PathBuf) {
        let should_prune = {
            let mut last = self.last_prune.lock().unwrap();
            if last.elapsed() >= PRUNE_INTERVAL {
                *last = Instant::now();
                true
            } else {
                false
            }
        };
        if should_prune {
            tokio::task::spawn_blocking(move || prune_disk_cache(&root.join(".image-cache")));
        }
    }
}

fn prune_disk_cache(cache_root: &FsPath) {
    let mut files: Vec<(PathBuf, u64, SystemTime)> = Vec::new();
    let mut total: u64 = 0;
    fn walk(dir: &FsPath, files: &mut Vec<(PathBuf, u64, SystemTime)>, total: &mut u64) {
        let Ok(rd) = std::fs::read_dir(dir) else {
            return;
        };
        for entry in rd.flatten() {
            let path = entry.path();
            let Ok(md) = entry.metadata() else { continue };
            if md.is_dir() {
                walk(&path, files, total);
            } else if path.extension().and_then(|s| s.to_str()) == Some("cache") {
                let len = md.len();
                let mtime = md.modified().unwrap_or(SystemTime::UNIX_EPOCH);
                *total += len;
                files.push((path, len, mtime));
            }
        }
    }
    walk(cache_root, &mut files, &mut total);
    if total <= MAX_DISK_BYTES {
        return;
    }
    files.sort_by_key(|(_, _, mtime)| *mtime);
    let target = (MAX_DISK_BYTES * 85) / 100;
    let now = SystemTime::now();
    for (cache_path, len, scanned_mtime) in files {
        if total <= target {
            break;
        }
        // Re-check current metadata so a freshly overwritten file is never evicted by a stale scan.
        if let Ok(md) = std::fs::metadata(&cache_path) {
            if let Ok(cur_mtime) = md.modified() {
                if cur_mtime != scanned_mtime
                    || now.duration_since(cur_mtime).unwrap_or_default() < PRUNE_RECENT_GRACE
                {
                    continue;
                }
            }
        }
        let _ = std::fs::remove_file(&cache_path);
        total = total.saturating_sub(len);
    }
}

/// Encode content-type, expiry timestamp, and payload into one atomic binary blob
/// so readers never observe mismatched or missing MIME metadata during concurrent prunes.
fn encode_disk_entry(img: &CachedImage) -> Option<Vec<u8>> {
    let ct = img.content_type.as_bytes();
    let ct_len = u16::try_from(ct.len()).ok()?;
    let mut buf = Vec::with_capacity(DISK_MAGIC.len() + 8 + 2 + ct.len() + img.data.len());
    buf.extend_from_slice(DISK_MAGIC);
    buf.extend_from_slice(&img.expires_at_secs.to_be_bytes());
    buf.extend_from_slice(&ct_len.to_be_bytes());
    buf.extend_from_slice(ct);
    buf.extend_from_slice(&img.data);
    Some(buf)
}

fn decode_disk_entry(raw: Vec<u8>) -> Option<CachedImage> {
    let header_len = DISK_MAGIC.len() + 8 + 2;
    if raw.len() <= header_len || &raw[..DISK_MAGIC.len()] != DISK_MAGIC {
        return None;
    }
    let expires_at_secs = u64::from_be_bytes(raw[5..13].try_into().ok()?);
    if unix_now_secs() >= expires_at_secs {
        return None;
    }
    let ct_len = u16::from_be_bytes(raw[13..15].try_into().ok()?) as usize;
    let data_start = header_len.checked_add(ct_len)?;
    if data_start >= raw.len() {
        return None;
    }
    let content_type = std::str::from_utf8(&raw[header_len..data_start])
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or("application/octet-stream")
        .to_string();
    let bytes = Bytes::from(raw).slice(data_start..);
    if bytes.is_empty() {
        return None;
    }
    Some(CachedImage {
        data: bytes,
        content_type,
        expires_at_secs,
        disk_cacheable: true,
    })
}

async fn read_disk_cache(root: &FsPath, plugin_id: &str, hash: &str) -> Option<CachedImage> {
    let path = disk_path(root, plugin_id, hash);
    let raw = tokio::fs::read(&path).await.ok()?;
    match decode_disk_entry(raw) {
        Some(hit) => Some(hit),
        None => {
            let _ = tokio::fs::remove_file(&path).await;
            None
        }
    }
}

async fn write_disk_cache(root: &FsPath, plugin_id: &str, hash: &str, img: CachedImage) {
    let Some(encoded) = encode_disk_entry(&img) else {
        return;
    };
    let path = disk_path(root, plugin_id, hash);
    let _ = tokio::task::spawn_blocking(move || {
        let _ = crate::store::atomic_write(&path, &encoded);
    })
    .await;
}

pub(super) async fn serve_cached_image(
    State(weak): State<Weak<PluginManager>>,
    AxumPath((plugin_id, hash)): AxumPath<(String, String)>,
    method: Method,
    incoming: HeaderMap,
) -> Response<Body> {
    let result = async {
        if !matches!(method, Method::GET | Method::HEAD) {
            return Err(PluginError::invalid("不支持该请求方法"));
        }
        if !is_valid_hex64(&hash) {
            return Err(PluginError::new("NOT_FOUND", "图片资源不存在"));
        }
        let manager = weak.upgrade().ok_or_else(PluginError::cancelled)?;
        let key = (plugin_id.clone(), hash.clone());
        let entry = {
            let mut reg = manager.sessions.image_cache.registered.lock().unwrap();
            let Some(e) = reg.get_mut(&key) else {
                return Err(PluginError::new("NOT_FOUND", "图片资源未注册"));
            };
            e.last_access = Instant::now();
            e.clone()
        };
        if !manager
            .revision(&plugin_id)
            .await
            .is_ok_and(|rev| rev == entry.revision)
        {
            return Err(PluginError::cancelled());
        }
        let etag = format!("\"{hash}\"");
        // Fast path: disk cache hit (zero upstream network, zero AES-CBC decrypt).
        if let Some(hit) = read_disk_cache(manager.root(), &plugin_id, &hash).await {
            if incoming
                .get("if-none-match")
                .and_then(|v| v.to_str().ok())
                .is_some_and(|v| v.trim() == etag)
            {
                let remaining = hit.expires_at_secs.saturating_sub(unix_now_secs());
                return Ok(Response::builder()
                    .status(StatusCode::NOT_MODIFIED)
                    .header("etag", etag)
                    .header("cache-control", format!("public, max-age={remaining}"))
                    .body(Body::empty())
                    .unwrap());
            }
            return Ok(image_ok_response(hit, &etag, method));
        }
        // Single-flight upstream fetch keyed by `(plugin_id, revision, hash)` so a plugin
        // reload or setting change never joins a stale revision's in-flight request.
        let flight_key: InflightKey = (plugin_id.clone(), entry.revision.clone(), hash.clone());
        let mut rx = {
            let mut inflight = manager.sessions.image_cache.inflight.lock().unwrap();
            if let Some(existing) = inflight.get(&flight_key) {
                existing.clone()
            } else {
                let (tx, rx) = watch::channel(None);
                inflight.insert(flight_key.clone(), rx.clone());
                let mgr = manager.clone();
                let reg_entry = entry.clone();
                let pid = plugin_id.clone();
                let expected_rev = entry.revision.clone();
                let h = hash.clone();
                let map_key = flight_key.clone();
                let cancel = manager.sessions.image_cache.plugin_token(&plugin_id);
                tokio::spawn(async move {
                    struct InflightCleanup {
                        mgr: Arc<PluginManager>,
                        key: InflightKey,
                    }
                    impl Drop for InflightCleanup {
                        fn drop(&mut self) {
                            self.mgr
                                .sessions
                                .image_cache
                                .inflight
                                .lock()
                                .unwrap_or_else(|e| e.into_inner())
                                .remove(&self.key);
                        }
                    }
                    let _cleanup = InflightCleanup {
                        mgr: mgr.clone(),
                        key: map_key,
                    };
                    let fetched = fetch_and_transform_image(&mgr, &reg_entry, &cancel).await;
                    let final_res = match fetched {
                        Ok(img) => {
                            if img.disk_cacheable && img.data.len() <= MAX_RESOURCE {
                                let disk_lock = mgr.sessions.image_cache.plugin_disk_lock(&pid);
                                let _disk_guard = disk_lock.lock().await;
                                let commit_valid = !cancel.is_cancelled()
                                    && mgr
                                        .revision(&pid)
                                        .await
                                        .is_ok_and(|rev| rev == expected_rev);
                                if !commit_valid {
                                    Err(PluginError::cancelled())
                                } else {
                                    write_disk_cache(mgr.root(), &pid, &h, img.clone()).await;
                                    mgr.sessions
                                        .image_cache
                                        .maybe_spawn_prune(mgr.root().to_path_buf());
                                    Ok(img)
                                }
                            } else if !cancel.is_cancelled()
                                && mgr
                                    .revision(&pid)
                                    .await
                                    .is_ok_and(|rev| rev == expected_rev)
                            {
                                Ok(img)
                            } else {
                                Err(PluginError::cancelled())
                            }
                        }
                        Err(e) => Err(e),
                    };
                    let _ = tx.send(Some(final_res));
                });
                rx
            }
        };
        let img = loop {
            if let Some(res) = rx.borrow().clone() {
                break res?;
            }
            rx.changed()
                .await
                .map_err(|_| PluginError::internal("图片加载失败"))?;
        };
        if !manager
            .revision(&plugin_id)
            .await
            .is_ok_and(|rev| rev == entry.revision)
        {
            return Err(PluginError::cancelled());
        }
        Ok(image_ok_response(img, &etag, method))
    }
    .await;
    cors(result.unwrap_or_else(|e| {
        Response::builder()
            .status(match e.code.as_str() {
                "NOT_FOUND" => 404,
                "CANCELLED" => 410,
                "UNSUPPORTED" => 422,
                _ => 502,
            })
            .header("cache-control", "no-store")
            .header("content-type", "text/plain; charset=utf-8")
            .body(Body::from(e.message))
            .unwrap()
    }))
}

fn image_ok_response(img: CachedImage, etag: &str, method: Method) -> Response<Body> {
    let cache_control = if img.disk_cacheable {
        let remaining = img.expires_at_secs.saturating_sub(unix_now_secs());
        format!("public, max-age={remaining}")
    } else {
        "private, no-store".into()
    };
    let mut builder = Response::builder()
        .status(StatusCode::OK)
        .header(
            "content-type",
            HeaderValue::from_str(&img.content_type)
                .unwrap_or_else(|_| HeaderValue::from_static("application/octet-stream")),
        )
        .header("content-length", img.data.len())
        .header("cache-control", cache_control);
    if img.disk_cacheable {
        builder = builder.header("etag", etag);
    }
    if method == Method::HEAD {
        builder.body(Body::empty()).unwrap()
    } else {
        builder.body(Body::from(img.data)).unwrap()
    }
}

async fn fetch_and_transform_image(
    manager: &Arc<PluginManager>,
    entry: &RegisteredImage,
    cancel: &CancellationToken,
) -> Result<CachedImage> {
    let _permit = tokio::select! {
        _ = cancel.cancelled() => return Err(PluginError::cancelled()),
        p = tokio::time::timeout(IMAGE_BODY_TIMEOUT, IMAGE_TRANSFERS.clone().acquire_owned()) => {
            p.map_err(|_| PluginError::timeout())?
                .map_err(|_| PluginError::cancelled())?
        }
    };
    let r = &entry.resource;
    let mut headers = network::headers(&r.headers)?;
    headers.remove("authorization");
    headers.remove("cookie");
    let mut upstream = tokio::time::timeout(
        IMAGE_HEADER_TIMEOUT,
        entry.network.request(
            &r.url,
            Method::GET,
            headers,
            None,
            false,
            true,
            network::Queue::Media,
            cancel,
        ),
    )
    .await
    .map_err(|_| PluginError::timeout())??;
    if !upstream.status().is_success() {
        return Err(PluginError::new("UPSTREAM_ERROR", "图片加载失败"));
    }
    let received_at = unix_now_secs();
    let final_url = upstream.url().clone();
    let ttl_opt = cache_ttl_from_response(upstream.headers(), received_at);
    let mut content_type = upstream
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("application/octet-stream")
        .to_string();
    let mut data = Vec::new();
    let body_deadline = tokio::time::Instant::now() + IMAGE_BODY_TIMEOUT;
    loop {
        let chunk = tokio::select! {
            _ = cancel.cancelled() => return Err(PluginError::cancelled()),
            v = tokio::time::timeout_at(body_deadline, upstream.chunk()) => {
                v.map_err(|_| PluginError::timeout())?
                    .map_err(|_| PluginError::new("NETWORK", "图片读取失败"))?
            }
        };
        let Some(chunk) = chunk else {
            break;
        };
        if data.len() + chunk.len() > MAX_RESOURCE {
            return Err(PluginError::invalid("图片超过大小上限"));
        }
        data.extend_from_slice(&chunk);
    }
    if let Some(t) = r.transforms.get("image").filter(|v| !v.is_null()) {
        match t["type"].as_str() {
            Some("aes-cbc") => {
                let b64 = |key: &str| {
                    base64::engine::general_purpose::STANDARD
                        .decode(t[key].as_str().unwrap_or(""))
                        .map_err(|_| PluginError::invalid("AES 资源参数需要 Base64"))
                };
                data = crate::native::aes_transform(
                    &json!({"mode":"cbc","padding":t["padding"].as_str().unwrap_or("pkcs7")}),
                    b64("key")?,
                    b64("iv")?,
                    data,
                    vec![],
                    false,
                )?;
            }
            Some("plugin") => {
                let params = Transfer::Object(BTreeMap::from([
                    ("url".into(), Transfer::String(final_url.to_string())),
                    ("kind".into(), Transfer::String("image".into())),
                    ("name".into(), Transfer::from_json(t["name"].clone())),
                    ("state".into(), Transfer::from_json(t["state"].clone())),
                    ("data".into(), Transfer::Bytes(data)),
                    ("contentType".into(), Transfer::String(content_type.clone())),
                ]));
                let result = tokio::select! {
                    _ = cancel.cancelled() => return Err(PluginError::cancelled()),
                    v = manager.call_transfer(
                        &r.provider,
                        "transformResource",
                        params,
                        uuid::Uuid::new_v4().to_string(),
                    ) => v?,
                };
                data = result
                    .field("data")
                    .ok_or_else(|| PluginError::internal("变换缺少 data"))?
                    .bytes()?;
                if let Some(v) = result.json()["contentType"].as_str() {
                    content_type = v.into();
                }
            }
            _ => return Err(PluginError::new("UNSUPPORTED", "未知资源变换")),
        }
    }
    let is_image_mime = content_type
        .split(';')
        .next()
        .is_some_and(|m| m.trim().to_ascii_lowercase().starts_with("image/"));
    if !is_image_mime {
        content_type = "application/octet-stream".into();
    }
    let (disk_cacheable, expires_at_secs) = match ttl_opt {
        Some(ttl) if is_image_mime => (true, received_at.saturating_add(ttl)),
        _ => (false, 0),
    };
    Ok(CachedImage {
        data: Bytes::from(data),
        content_type,
        expires_at_secs,
        disk_cacheable,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{http::Uri, routing::get};
    use std::sync::atomic::AtomicUsize;

    #[test]
    fn canonical_url_strips_cdn_signature_params_and_preserves_semantic_ones() {
        let a = canonical_image_url(
            "https://images.example.com/a/b.jpg?auth_key=1700000000-0-0-abc&w=300&h=400",
        )
        .unwrap();
        let b = canonical_image_url(
            "https://images.example.com/a/b.jpg?h=400&w=300&auth_key=1999999999-0-0-xyz&x-amz-signature=deadbeef",
        )
        .unwrap();
        assert_eq!(a, b);
        assert_eq!(a, "https://images.example.com/a/b.jpg?h=400&w=300");
        assert_ne!(
            content_hash("plugin.a", &a, &json!({}), &Value::Null),
            content_hash("plugin.b", &a, &json!({}), &Value::Null)
        );
    }

    #[tokio::test]
    async fn disk_cache_hits_across_restarts_respects_cache_control_and_isolates_ports() {
        let hits = Arc::new(AtomicUsize::new(0));
        let h_clone = hits.clone();
        let router = Router::new().route(
            "/*path",
            get(move |uri: Uri| {
                let h = h_clone.clone();
                async move {
                    if uri.path() == "/video.m3u8" {
                        return Response::builder()
                            .status(200)
                            .header("content-type", "application/vnd.apple.mpegurl")
                            .body(Body::from("#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-ENDLIST\n"))
                            .unwrap();
                    }
                    h.fetch_add(1, Ordering::AcqRel);
                    if uri.path() == "/no-store.jpg" {
                        return Response::builder()
                            .status(200)
                            .header("content-type", "image/jpeg")
                            .header("cache-control", "private, no-store")
                            .body(Body::from("private-bytes"))
                            .unwrap();
                    }
                    Response::builder()
                        .status(200)
                        .header("content-type", "image/jpeg")
                        .header("cache-control", "public, max-age=3600")
                        .body(Body::from("jpeg-bytes-1234"))
                        .unwrap()
                }
            }),
        );
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base = format!("http://{}", listener.local_addr().unwrap());
        let server = tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });

        let dir = tempfile::tempdir().unwrap();
        let source_a = format!(
            r#"export const meta={{id:"fixture.img.a",name:"ImgA",version:"1.0.0",protocol:1,allowInsecureHttp:true}};
export default ()=>({{media:{{getDetail(){{}},resolvePlayback(){{return {{streams:[{{url:"{base}/video.m3u8",format:"hls"}}]}};}}}}}});"#
        );
        let source_b = r#"export const meta={id:"fixture.img.b",name:"ImgB",version:"1.0.0",protocol:1,allowInsecureHttp:true};
export default ()=>({media:{getDetail(){},resolvePlayback(){}}});"#;

        let client = reqwest::Client::builder().no_proxy().build().unwrap();
        let hash_from_run1: String;
        {
            let m = Arc::new(PluginManager::with_mode(dir.path().into(), Some(false)).unwrap());
            m.import_code(source_a.clone(), None, false).await.unwrap();
            m.import_code(source_b.into(), None, false).await.unwrap();
            let prep = m
                .prepare_assets(
                    "fixture.img.a",
                    vec![json!(format!("{base}/cover.jpg?auth_key=first-token"))],
                )
                .await
                .unwrap();
            let url = prep["urls"][0].as_str().unwrap().to_string();
            assert!(url.contains("/hpp/img/fixture.img.a/"), "got {url}");
            hash_from_run1 = url.rsplit('/').next().unwrap().to_string();
            let resp = client.get(&url).send().await.unwrap();
            assert_eq!(resp.status(), 200);
            assert!(resp.headers()["cache-control"]
                .to_str()
                .unwrap()
                .starts_with("public, max-age="));
            assert_eq!(resp.text().await.unwrap(), "jpeg-bytes-1234");
            assert_eq!(hits.load(Ordering::Acquire), 1);

            // Dedicated image port is physically separate from media playback port.
            let media_prep = m
                .prepare_media("fixture.img.a", json!({"mediaId":"1"}), 0, None, "r1".into())
                .await
                .unwrap();
            let img_parsed = url::Url::parse(&url).unwrap();
            let media_parsed = url::Url::parse(&media_prep.url).unwrap();
            assert_ne!(img_parsed.port(), media_parsed.port());

            // Cross-plugin isolation: plugin B cannot fetch plugin A's hash.
            let cross = url.replace("/fixture.img.a/", "/fixture.img.b/");
            assert_eq!(client.get(&cross).send().await.unwrap().status(), 404);

            // Custom auth headers & credential query params stay off public cache.
            let priv_prep = m
                .prepare_assets(
                    "fixture.img.a",
                    vec![
                        json!({"url": format!("{base}/priv.jpg"), "headers": {"X-API-Key": "secret"}}),
                        json!(format!("{base}/tok.jpg?token=abc")),
                    ],
                )
                .await
                .unwrap();
            assert!(!priv_prep["urls"][0].as_str().unwrap().contains("/hpp/img/"));
            assert!(!priv_prep["urls"][1].as_str().unwrap().contains("/hpp/img/"));

            // Upstream Cache-Control: private, no-store is never persisted to disk.
            let ns_prep = m
                .prepare_assets("fixture.img.a", vec![json!(format!("{base}/no-store.jpg"))])
                .await
                .unwrap();
            let ns_url = ns_prep["urls"][0].as_str().unwrap();
            let r1 = client.get(ns_url).send().await.unwrap();
            assert_eq!(r1.headers()["cache-control"], "private, no-store");
            assert_eq!(r1.text().await.unwrap(), "private-bytes");
            let r2 = client.get(ns_url).send().await.unwrap();
            assert_eq!(r2.text().await.unwrap(), "private-bytes");
            assert_eq!(hits.load(Ordering::Acquire), 3);
        }

        // Restart PluginManager with rotated auth_key: must hit disk cache with ZERO upstream fetches!
        {
            let m = Arc::new(PluginManager::with_mode(dir.path().into(), Some(false)).unwrap());
            let prep = m
                .prepare_assets(
                    "fixture.img.a",
                    vec![json!(format!("{base}/cover.jpg?auth_key=rotated-token-2"))],
                )
                .await
                .unwrap();
            let url = prep["urls"][0].as_str().unwrap().to_string();
            assert_eq!(url.rsplit('/').next().unwrap(), hash_from_run1);
            let resp = client.get(&url).send().await.unwrap();
            assert_eq!(resp.status(), 200);
            assert_eq!(resp.text().await.unwrap(), "jpeg-bytes-1234");
            assert_eq!(
                hits.load(Ordering::Acquire),
                3,
                "restarted app with rotated auth_key must hit disk cache with 0 upstream requests"
            );
        }
        server.abort();
    }

    #[test]
    fn duplicate_query_order_and_multi_header_cache_policy() {
        // Repeated query parameter order is preserved while distinct keys normalize stably.
        assert_ne!(
            canonical_image_url("https://images.example.com/p.jpg?step=a&step=b"),
            canonical_image_url("https://images.example.com/p.jpg?step=b&step=a")
        );
        assert_eq!(
            canonical_image_url("https://images.example.com/p.jpg?w=300&h=400"),
            canonical_image_url("https://images.example.com/p.jpg?h=400&w=300")
        );

        // Multiple Cache-Control lines: any no-store disables caching.
        let mut h = reqwest::header::HeaderMap::new();
        h.append("cache-control", HeaderValue::from_static("public, max-age=3600"));
        h.append("cache-control", HeaderValue::from_static("no-store"));
        assert_eq!(cache_ttl_from_response(&h, 1_700_000_000), None);

        // Multiple Vary lines: any Cookie / * disables caching.
        let mut hv = reqwest::header::HeaderMap::new();
        hv.append("vary", HeaderValue::from_static("Accept-Encoding"));
        hv.append("vary", HeaderValue::from_static("Cookie"));
        assert_eq!(cache_ttl_from_response(&hv, 1_700_000_000), None);

        // Age is deducted from max-age.
        let mut ha = reqwest::header::HeaderMap::new();
        ha.insert("cache-control", HeaderValue::from_static("public, max-age=60"));
        ha.insert("age", HeaderValue::from_static("25"));
        assert_eq!(cache_ttl_from_response(&ha, 1_700_000_000), Some(35));

        // Expires: 0 is treated as already expired.
        let mut he = reqwest::header::HeaderMap::new();
        he.insert("expires", HeaderValue::from_static("0"));
        assert_eq!(cache_ttl_from_response(&he, 1_700_000_000), None);

        // Valid future IMF-fixdate Expires relative to Date works and subtracts Age.
        let mut hf = reqwest::header::HeaderMap::new();
        hf.insert("date", HeaderValue::from_static("Wed, 21 Oct 2015 07:28:00 GMT"));
        hf.insert("expires", HeaderValue::from_static("Wed, 21 Oct 2015 07:30:00 GMT"));
        hf.insert("age", HeaderValue::from_static("20"));
        assert_eq!(cache_ttl_from_response(&hf, 1_700_000_000), Some(100));
    }
}
