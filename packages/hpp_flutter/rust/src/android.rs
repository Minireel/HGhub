use jni::objects::{GlobalRef, JObject};
use jni::sys::{jboolean, JNI_FALSE, JNI_TRUE};
use jni::JNIEnv;
use std::sync::OnceLock;

static APPLICATION: OnceLock<GlobalRef> = OnceLock::new();

#[no_mangle]
pub extern "system" fn Java_com_hghub_hghub_MainActivity_initializeHpp(
    env: JNIEnv,
    _activity: JObject,
    application: JObject,
    bridge: JObject,
) -> jboolean {
    if !bridge.is_null() && LOGIN.get().is_none() {
        let (Ok(vm), Ok(reference)) = (env.get_java_vm(), env.new_global_ref(bridge)) else {
            return JNI_FALSE;
        };
        LOGIN.get_or_init(|| (vm, reference));
    }
    if APPLICATION.get().is_some() {
        return JNI_TRUE;
    }
    let (Ok(vm), Ok(application)) = (env.get_java_vm(), env.new_global_ref(application)) else {
        return JNI_FALSE;
    };
    APPLICATION.get_or_init(|| {
        // Retain the application reference for the lifetime of the process.
        unsafe {
            ndk_context::initialize_android_context(
                vm.get_java_vm_pointer().cast(),
                application.as_obj().as_raw().cast(),
            );
        }
        application
    });
    JNI_TRUE
}

use futures_util::future::BoxFuture;
use hghub_hpp::{
    network_policy,
    web_login::{LoginCompletion, LoginRequest, WebLoginProvider},
    PluginError, Result,
};
use jni::{
    objects::{JString, JValue},
    JavaVM,
};
use std::sync::{
    atomic::{AtomicI64, Ordering},
    Arc, Mutex,
};
use tokio::sync::oneshot;
use tokio_util::sync::CancellationToken;

static LOGIN: OnceLock<(JavaVM, GlobalRef)> = OnceLock::new();
static NEXT: AtomicI64 = AtomicI64::new(1);
type Pending = (i64, oneshot::Sender<Result<LoginCompletion>>);
static ACTIVE: Mutex<Option<Pending>> = Mutex::new(None);

pub fn login_supported() -> bool {
    LOGIN.get().is_some()
}

pub struct AndroidLogin;
struct Session(i64);

impl Session {
    fn dispatch(&self, request: Option<&str>) -> jni::errors::Result<()> {
        let (vm, bridge) = LOGIN.get().unwrap();
        let mut env = vm.attach_current_thread()?;
        if let Some(request) = request {
            let raw = env.new_string(request)?;
            env.call_method(
                bridge,
                "open",
                "(JLjava/lang/String;Z)V",
                &[
                    JValue::Long(self.0),
                    JValue::Object(&raw),
                    JValue::Bool(network_policy::strict_security().into()),
                ],
            )?;
        } else {
            env.call_method(bridge, "cancel", "(J)V", &[JValue::Long(self.0)])?;
        }
        Ok(())
    }
}

// The runtime drops the future on timeout or when the user leaves.
impl Drop for Session {
    fn drop(&mut self) {
        let pending = ACTIVE.lock().unwrap().take_if(|(id, _)| *id == self.0);
        if pending.is_some() {
            if let Err(e) = self.dispatch(None) {
                eprintln!("关闭网页登录窗口失败：{e}");
            }
        }
    }
}

impl WebLoginProvider for AndroidLogin {
    fn open(
        &self,
        _: String,
        request: Arc<LoginRequest>,
        cancel: CancellationToken,
    ) -> BoxFuture<'static, Result<LoginCompletion>> {
        Box::pin(async move {
            let raw = serde_json::to_string(request.as_ref())
                .map_err(|e| PluginError::internal(e.to_string()))?;
            let (tx, rx) = oneshot::channel();
            let id = NEXT.fetch_add(1, Ordering::Relaxed);
            {
                let mut active = ACTIVE.lock().unwrap();
                if active.is_some() {
                    return Err(PluginError::new("RATE_LIMITED", "请先关闭当前网页登录窗口"));
                }
                *active = Some((id, tx));
            }
            let session = Session(id);
            session
                .dispatch(Some(&raw))
                .map_err(|e| PluginError::internal(e.to_string()))?;
            tokio::select! {
                _ = cancel.cancelled() => Err(PluginError::cancelled()),
                result = rx => result.map_err(|_| PluginError::cancelled())?,
            }
        })
    }
}

#[no_mangle]
pub extern "system" fn Java_com_hghub_hghub_LoginBridge_complete(
    mut env: JNIEnv,
    _: JObject,
    id: i64,
    code: i32,
    payload: JString,
) {
    let Some((_, tx)) = ACTIVE.lock().unwrap().take_if(|(key, _)| *key == id) else {
        return;
    };
    let result = match code {
        -1 => env
            .get_string(&payload)
            .map_err(|_| PluginError::internal("登录结果读取失败"))
            .and_then(|s| {
                serde_json::from_str(&String::from(s))
                    .map_err(|_| PluginError::internal("登录结果无效"))
            }),
        0 => Err(PluginError::cancelled()),
        1 => Err(PluginError::new("NETWORK", "登录页面加载失败")),
        2 => Err(PluginError::new("RATE_LIMITED", "请先关闭当前网页登录窗口")),
        _ => Err(PluginError::internal("安卓网页登录失败")),
    };
    let _ = tx.send(result);
}

#[no_mangle]
pub extern "system" fn Java_com_hghub_hghub_LoginWebViewActivity_allowed(
    mut env: JNIEnv,
    _: JObject,
    raw: JString,
    strict: jboolean,
) -> jboolean {
    env.get_string(&raw)
        .is_ok_and(|value| {
            network_policy::parse_target_with_mode(&String::from(value), strict == JNI_TRUE).is_ok()
        })
        .into()
}
