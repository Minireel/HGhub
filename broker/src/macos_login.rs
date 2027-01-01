//! macOS isolated WKWebView login adapter implemented via the companion
//! `hghub-login` helper process over anonymous stdin/stdout JSON pipes.
use futures_util::future::BoxFuture;
use hghub_hpp::{
    web_login::{LoginCompletion, LoginRequest, WebLoginProvider},
    PluginError, Result,
};
use serde::Deserialize;
use std::{
    io::{Read, Write},
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::Arc,
    thread,
    time::Duration,
};
use tokio_util::sync::CancellationToken;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct HelperResponse {
    ok: bool,
    final_url: Option<String>,
    cookies: Option<Vec<serde_json::Value>>,
    code: Option<String>,
    message: Option<String>,
}

pub struct MacosLogin {
    helper: PathBuf,
}

impl MacosLogin {
    pub fn detect() -> Option<Self> {
        let exe = std::env::current_exe().ok()?;
        let helper = exe.with_file_name("hghub-login");
        helper.is_file().then_some(Self { helper })
    }
}

struct ChildGuard(Option<Child>);
impl Drop for ChildGuard {
    fn drop(&mut self) {
        if let Some(child) = &mut self.0 {
            if !matches!(child.try_wait(), Ok(Some(_))) {
                let _ = child.kill();
                let _ = child.wait();
            }
        }
    }
}

impl WebLoginProvider for MacosLogin {
    fn open(
        &self,
        _: String,
        request: Arc<LoginRequest>,
        cancel: CancellationToken,
    ) -> BoxFuture<'static, Result<LoginCompletion>> {
        let helper = self.helper.clone();
        Box::pin(async move {
            let (send, receive) = tokio::sync::oneshot::channel();
            thread::Builder::new()
                .name("hpp-macos-login".into())
                .spawn(move || {
                    let _ = send.send(run_helper(&helper, &request, &cancel));
                })
                .map_err(|e| PluginError::internal(format!("无法启动网页登录线程：{e}")))?;
            receive
                .await
                .map_err(|e| PluginError::internal(format!("网页登录任务中断：{e}")))?
        })
    }
}

fn run_helper(
    helper: &PathBuf,
    request: &LoginRequest,
    cancel: &CancellationToken,
) -> Result<LoginCompletion> {
    if cancel.is_cancelled() {
        return Err(PluginError::new("AUTH_CANCELLED", "已取消网页登录"));
    }
    let payload = serde_json::to_vec(request)
        .map_err(|e| PluginError::internal(format!("登录参数序列化失败：{e}")))?;
    let mut child = Command::new(helper)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| PluginError::internal(format!("无法启动网页登录窗口：{e}")))?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(&payload);
        let _ = stdin.flush();
    }
    let mut guard = ChildGuard(Some(child));
    loop {
        if cancel.is_cancelled() {
            drop(guard);
            return Err(PluginError::new("AUTH_CANCELLED", "已取消网页登录"));
        }
        let status = guard
            .0
            .as_mut()
            .expect("child present")
            .try_wait()
            .map_err(|e| PluginError::internal(format!("等待登录窗口失败：{e}")))?;
        if status.is_some() {
            break;
        }
        thread::sleep(Duration::from_millis(80));
    }
    let mut child = guard.0.take().expect("child present");
    let mut output = String::new();
    if let Some(mut stdout) = child.stdout.take() {
        stdout
            .read_to_string(&mut output)
            .map_err(|e| PluginError::internal(format!("读取登录结果失败：{e}")))?;
    }
    let line = output
        .lines()
        .find(|l| !l.trim().is_empty())
        .ok_or_else(|| PluginError::internal("网页登录窗口未返回结果"))?;
    let reply: HelperResponse = serde_json::from_str(line)
        .map_err(|_| PluginError::internal("网页登录窗口返回了无效响应"))?;
    if reply.ok {
        Ok(LoginCompletion {
            final_url: reply
                .final_url
                .ok_or_else(|| PluginError::internal("登录响应缺少地址"))?,
            cookies: reply.cookies.unwrap_or_default(),
        })
    } else {
        let code = reply.code.unwrap_or_else(|| "INTERNAL".into());
        let message = reply.message.unwrap_or_else(|| "网页登录失败".into());
        Err(PluginError::new(&code, message))
    }
}
