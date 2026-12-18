//! Android UI-to-HPP adapter. NSH's JS runtime never loads a plugin.
use futures_util::future::BoxFuture;
use hghub_hpp::{
    ipc, manager::DocumentReader, network_policy, proxy,
    web_login::{LoginCompletion, LoginRequest, WebLoginProvider},
    PluginError, PluginManager, Result,
};
use jni::{
    objects::{GlobalRef, JByteArray, JClass, JObject, JString, JValue},
    sys::{jboolean, jstring},
    JNIEnv, JavaVM,
};
use serde_json::{json, Value};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex, OnceLock},
};
use tokio::{runtime::Runtime, time::{sleep, Duration}};
use tokio_util::sync::CancellationToken;

struct Platform {
    vm: JavaVM,
    bridge: GlobalRef,
}

fn jni_error(_: jni::errors::Error) -> PluginError {
    // Do not surface credentials, document paths or WebView details.
    PluginError::internal("无法连接安卓平台服务")
}

impl Platform {
    fn call<T>(&self, f: impl FnOnce(&mut JNIEnv<'_>, &JObject<'_>) -> jni::errors::Result<T>) -> Result<T> {
        let mut env = self.vm.attach_current_thread().map_err(jni_error)?;
        let result = env.with_local_frame(24, |env| f(env, self.bridge.as_obj()));
        if env.exception_check().unwrap_or(false) { let _ = env.exception_clear(); }
        result.map_err(jni_error)
    }

    fn login(&self, command: &str, id: &str, args: &str) -> Result<String> {
        self.call(|env, obj| {
            let cmd = JObject::from(env.new_string(command)?);
            let id = JObject::from(env.new_string(id)?);
            let args = JObject::from(env.new_string(args)?);
            let result = env.call_method(obj, "loginBridge",
                "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                &[JValue::Object(&cmd),JValue::Object(&id),JValue::Object(&args)])?.l()?;
            if result.is_null() { return Ok(String::new()); }
            let result = JString::from(result);
            let text = env.get_string(&result)?.into();
            Ok(text)
        })
    }
}

impl DocumentReader for Platform {
    fn read(&self, location: &str, limit: usize) -> Result<Vec<u8>> {
        self.call(|env, obj| {
            let uri = JObject::from(env.new_string(location)?);
            let result = env.call_method(obj, "readDocument", "(Ljava/lang/String;I)[B",
                &[JValue::Object(&uri),JValue::Int(limit.min(2*1024*1024) as i32)])?.l()?;
            env.convert_byte_array(JByteArray::from(result))
        })
    }
    fn resolve_relative(&self, base: &str, reference: &str) -> Result<String> {
        self.call(|env, obj| {
            let base = JObject::from(env.new_string(base)?);
            let reference = JObject::from(env.new_string(reference)?);
            let result = env.call_method(obj, "resolveDocument",
                "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                &[JValue::Object(&base),JValue::Object(&reference)])?.l()?;
            let result = JString::from(result);
            let text = env.get_string(&result)?.into();
            Ok(text)
        })
    }
}

struct Login(Arc<Platform>);
struct LoginScope { bridge: Arc<Platform>, id: String }
impl Drop for LoginScope {
    fn drop(&mut self) { let _ = self.bridge.login("close", &self.id, ""); }
}
impl WebLoginProvider for Login {
    fn open(&self, _: String, request: Arc<LoginRequest>, cancel: CancellationToken)
        -> BoxFuture<'static, Result<LoginCompletion>>
    {
        let bridge = self.0.clone();
        Box::pin(async move {
            if cancel.is_cancelled() { return Err(PluginError::cancelled()); }
            let id = uuid::Uuid::new_v4().to_string();
            let encoded = serde_json::to_string(&*request)
                .map_err(|_| PluginError::internal("无法准备网页登录"))?;
            handle_login_reply(&bridge.login("open",&id,&encoded)?)?;
            // A dropped future (runtime timeout, plugin unload or cancellation) also closes the
            // isolated Activity. No WebView result is ever relayed to NSH's UI runtime.
            let _close = LoginScope {bridge: bridge.clone(), id:id.clone()};
            loop {
                tokio::select! { biased;
                    _ = cancel.cancelled() => return Err(PluginError::cancelled()),
                    _ = sleep(Duration::from_millis(200)) => {}
                };
                if let Some(value)=handle_login_reply(&bridge.login("poll",&id,"")?)? {
                    return serde_json::from_value(value)
                        .map_err(|_| PluginError::internal("网页登录结果无效"));
                }
            }
        })
    }
}

fn handle_login_reply(raw: &str) -> Result<Option<Value>> {
    if raw.is_empty() { return Ok(None); }
    let response: Value = serde_json::from_str(raw)
        .map_err(|_| PluginError::internal("网页登录结果无效"))?;
    if response["ok"].as_bool() == Some(true) {
        return Ok(response.get("data").cloned());
    }
    Err(match response["error"]["code"].as_str() {
        Some("CANCELLED") => PluginError::cancelled(),
        Some("RATE_LIMITED") => PluginError::new("RATE_LIMITED","请先关闭当前网页登录"),
        Some("NETWORK") => PluginError::new("NETWORK","登录页面加载失败"),
        Some("UNSUPPORTED") => PluginError::new("UNSUPPORTED","当前系统 WebView 不支持隔离登录"),
        _ => PluginError::internal("无法完成网页登录"),
    })
}

struct Host {
    root: PathBuf,
    runtime: Runtime,
    manager: Arc<PluginManager>,
    prefs_lock: Mutex<()>,
    shutdown: CancellationToken,
}

// The Application/JVM belongs to the whole Android process. Manager and Tokio
// lifetime are individually owned by the Activity; JNI never runs on its UI loop.
static OWNER: Mutex<Option<Arc<Host>>> = Mutex::new(None);
static NDK_APP: OnceLock<GlobalRef> = OnceLock::new();

impl Host {
    fn open(root: PathBuf, bridge: Arc<Platform>, login: bool) -> Result<Self> {
        fs::create_dir_all(&root)?;
        let runtime=tokio::runtime::Builder::new_multi_thread().enable_all().worker_threads(3).build()?;
        let manager={
            let _runtime=runtime.enter();
            network_policy::bind_security(&root);
            proxy::bind(&root);
            let manager=PluginManager::open(root.join("hpp"))?.with_document_reader(bridge.clone());
            if login { manager.with_web_login(Arc::new(Login(bridge))) } else { manager }
        };
        Ok(Self { root, runtime, manager: Arc::new(manager), prefs_lock: Mutex::new(()), shutdown: CancellationToken::new() })
    }

    fn prefs(&self, update: Option<&Value>) -> Result<Value> {
        let _guard=self.prefs_lock.lock().map_err(|_| PluginError::internal("偏好锁不可用"))?;
        let path=self.root.join("preferences.json");
        let mut prefs: serde_json::Map<String,Value> = match fs::read(&path) {
            Ok(raw) => serde_json::from_slice(&raw).map_err(|_| PluginError::internal("偏好内容无效，原文件已保留"))?,
            Err(e) if e.kind()==std::io::ErrorKind::NotFound => Default::default(),
            Err(e)=>return Err(e.into()),
        };
        if let Some(args)=update {
            let key=args["key"].as_str().filter(|s| !s.is_empty() && s.len()<=128)
                .ok_or_else(||PluginError::invalid("缺少偏好键"))?;
            let value=args.get("value").ok_or_else(||PluginError::invalid("缺少偏好值"))?;
            prefs.insert(key.into(),value.clone());
            let mut tmp=tempfile::NamedTempFile::new_in(&self.root)?;
            serde_json::to_writer(&mut tmp,&prefs).map_err(|_|PluginError::internal("保存偏好失败"))?;
            tmp.as_file().sync_all()?;
            tmp.persist(&path).map_err(|e|e.error)?;
        }
        Ok(Value::Object(prefs))
    }

    async fn dispatch(&self, req: Value) -> Result<Value> {
        let args=&req["args"];
        match req["command"].as_str() {
            Some("hpp_manage") => {
                let action=args["action"].as_str().ok_or_else(||PluginError::invalid("缺少 HPP 方法"))?;
                let parameters=args.get("params").cloned().unwrap_or_else(||json!({}));
                if action=="distribution.preview" {
                    let selectable=|s:&str| s.starts_with("content://") || url::Url::parse(s).is_ok_and(|u|
                        matches!(u.scheme(),"http"|"https") && u.host_str().is_some() && u.password().is_none() && u.username().is_empty());
                    if !parameters["locations"].as_array().is_some_and(|list| list.iter().all(|r|r.as_str().is_some_and(selectable))) {
                        return Err(PluginError::invalid("仅可导入已授权的文件或 HTTP(S) 插件列表"));
                    }
                }
                ipc::dispatch(&self.manager,action.into(),parameters).await
            }
            Some("app_boot")=>Ok(json!({"strict_security":network_policy::strict_security()})),
            Some("security_set")=>{
                let strict=args["strict"].as_bool().ok_or_else(||PluginError::invalid("缺少网络安全设置"))?;
                network_policy::set_strict_security(strict).map_err(PluginError::internal)?;
                Ok(json!(network_policy::strict_security()))
            }
            Some("prefs_get")=>self.prefs(None),
            Some("prefs_set")=>self.prefs(Some(args)),
            // Player may obtain only another reference to the host-owned current session, not
            // activate a request-supplied URL; the data source separately checks every segment.
            Some("player.source")=>{
                let id=args["sessionId"].as_str().unwrap_or("");
                let version=args["version"].as_u64().ok_or_else(|| PluginError::invalid("缺少媒体版本"))?;
                let media=self.manager.native_media_for_session(id,version)
                    .ok_or_else(||PluginError::new("NOT_FOUND","播放资源已失效"))?;
                Ok(json!({"url":media.url,"format":media.format,"sessionId":media.session_id,"version":media.version}))
            }
            _=>Err(PluginError::new("UNSUPPORTED","当前安卓宿主不支持此操作"))
        }
    }
}

fn jtext(env: &mut JNIEnv<'_>, value: &JString<'_>) -> Result<String> {
    let text=env.get_string(value).map_err(jni_error)?;
    Ok(text.into())
}
fn result(env: &mut JNIEnv<'_>, reply: Result<Value>) -> jstring {
    let payload=match reply { Ok(data)=>json!({"ok":true,"data":data}),Err(error)=>json!({"ok":false,"error":error}) };
    env.new_string(payload.to_string()).map_or(std::ptr::null_mut(),JString::into_raw)
}
fn guarded(f: impl FnOnce()->Result<Value>) -> Result<Value> {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)).unwrap_or_else(|_|Err(PluginError::internal("安卓插件服务出错")))
}

#[no_mangle]
extern "system" fn Java_com_hghub_nsh_preview_HPPBridge_create(
    mut env: JNIEnv, _: JClass, app: JObject, root: JString, bridge: JObject, login: jboolean,
) -> jstring {
    let reply=guarded(|| {
        let mut owner=OWNER.lock().map_err(|_|PluginError::internal("插件服务不可用"))?;
        if owner.is_some(){return Err(PluginError::internal("插件服务已经启动"));}
        let root=PathBuf::from(jtext(&mut env,&root)?);
        if !Path::new(&root).is_absolute(){return Err(PluginError::invalid("应用数据目录无效"));}
        let vm=env.get_java_vm().map_err(jni_error)?;
        if NDK_APP.get().is_none() {
            let app=env.new_global_ref(app).map_err(jni_error)?;
            #[cfg(target_os = "android")]
            unsafe { ndk_context::initialize_android_context(vm.get_java_vm_pointer().cast(), app.as_obj().as_raw().cast()); }
            let _=NDK_APP.set(app);
        }
        let uses=Arc::new(Platform{vm,bridge:env.new_global_ref(bridge).map_err(jni_error)?});
        *owner=Some(Arc::new(Host::open(root,uses,login!=0)?));
        Ok(Value::Null)
    });
    result(&mut env,reply)
}

#[no_mangle]
extern "system" fn Java_com_hghub_nsh_preview_HPPBridge_dispatch(
    mut env: JNIEnv, _: JClass, raw: JString,
) -> jstring {
    let reply=guarded(|| {
        let raw=jtext(&mut env,&raw)?;
        if raw.len()>16*1024*1024{return Err(PluginError::invalid("请求超过 16 MiB，请分批导入"));}
        let req=serde_json::from_str(&raw).map_err(|_|PluginError::invalid("请求格式无效"))?;
        let h=OWNER.lock().map_err(|_|PluginError::internal("插件服务不可用"))?
            .clone().ok_or_else(PluginError::cancelled)?;
        h.runtime.block_on(async {
            tokio::select! { biased;
                _=h.shutdown.cancelled()=>Err(PluginError::cancelled()),
                result=h.dispatch(req)=>result,
            }
        })
    });
    result(&mut env,reply)
}

#[no_mangle]
extern "system" fn Java_com_hghub_nsh_preview_HPPBridge_destroy(_: JNIEnv, _: JClass) {
    let _=guarded(||{
        if let Some(host)=OWNER.lock().map_err(|_|PluginError::internal("插件服务不可用"))?.take(){
            host.shutdown.cancel();
        }
        Ok(Value::Null)
    });
}
