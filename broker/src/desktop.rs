//! Only the trusted application can ask for these native services. Plugin code
//! cannot access this transport, a shell, NSH, or the picker.
use super::{field, network_policy, PluginError, Result};
use serde_json::{json, Value};
use windows::{
    core::{implement, w, Result as WinResult, BSTR, HRESULT, PCWSTR},
    Win32::{
        Media::MediaFoundation::*,
        System::Com::*,
        UI::{
            Shell::{Common::COMDLG_FILTERSPEC, *},
            WindowsAndMessaging::SW_SHOWNORMAL,
        },
    },
};

struct Apartment;
impl Drop for Apartment {
    fn drop(&mut self) {
        unsafe { CoUninitialize() };
    }
}
fn init(mode: COINIT) -> Result<Apartment> {
    unsafe { CoInitializeEx(None, mode).ok() }
        .map_err(|e| PluginError::internal(format!("无法初始化 Windows 接口：{e}")))?;
    Ok(Apartment)
}

pub fn run(command: &str, args: &Value) -> Result<Value> {
    if command == "media_capabilities" {
        return Ok(probe());
    }
    let _apt = init(COINIT_APARTMENTTHREADED)?;
    match command {
        "pick_plugin_files" | "pick_plugin_directory" => {
            let folder = command == "pick_plugin_directory";
            let result = pick(folder)
                .map_err(|e| PluginError::internal(format!("无法打开文件选择器：{e}")))?;
            if folder {
                Ok(json!(result.into_iter().next()))
            } else {
                Ok(json!(result))
            }
        }
        "open_url" | "open_external_media" => {
            let target = field(args, "url")?;
            let target = if command == "open_external_media" {
                hghub_hpp::model::url(target, true, true)?;
                target.to_owned()
            } else {
                network_policy::parse_target(target)
                    .map_err(PluginError::invalid)?
                    .to_string()
            };
            let path: Vec<u16> = target.encode_utf16().chain([0]).collect();
            // SAFETY: NUL-terminated URI validated above, no command shell or extra arguments.
            let result = unsafe {
                ShellExecuteW(
                    None,
                    w!("open"),
                    PCWSTR(path.as_ptr()),
                    None,
                    None,
                    SW_SHOWNORMAL,
                )
            };
            if (result.0 as isize) <= 32 {
                return Err(PluginError::internal("系统无法打开该地址，请检查默认应用"));
            }
            Ok(Value::Null)
        }
        _ => Err(PluginError::new("UNSUPPORTED", "不支持此系统操作")),
    }
}

fn pick(folder: bool) -> WinResult<Vec<String>> {
    // SAFETY: in a dedicated STA on a blocking worker. All shell COM objects
    // are released on this thread and all returned path buffers are freed.
    unsafe {
        let dialog: IFileOpenDialog =
            CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER)?;
        let mut options =
            dialog.GetOptions()? | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_DONTADDTORECENT;
        if folder {
            options |= FOS_PICKFOLDERS;
            dialog.SetTitle(w!("选择插件目录"))?;
        } else {
            options |= FOS_ALLOWMULTISELECT | FOS_FILEMUSTEXIST;
            dialog.SetTitle(w!("导入 HPP 插件或列表"))?;
            dialog.SetFileTypes(&[COMDLG_FILTERSPEC {
                pszName: w!("HPP 插件或列表"),
                pszSpec: w!("*.js;*.mjs;*.json"),
            }])?;
        }
        dialog.SetOptions(options)?;
        if let Err(e) = dialog.Show(None) {
            if e.code() == HRESULT::from_win32(1223) {
                return Ok(vec![]);
            }
            return Err(e);
        }
        let items = dialog.GetResults()?;
        let mut paths = Vec::new();
        for i in 0..items.GetCount()? {
            let text = items.GetItemAt(i)?.GetDisplayName(SIGDN_FILESYSPATH)?;
            let path = text.to_string();
            CoTaskMemFree(Some(text.0.cast()));
            paths.push(path?);
        }
        Ok(paths)
    }
}

#[implement(IMFMediaEngineNotify)]
struct Notify;
impl IMFMediaEngineNotify_Impl for Notify_Impl {
    fn EventNotify(&self, _: u32, _: usize, _: u32) -> WinResult<()> {
        Ok(())
    }
}

fn probe() -> Value {
    // HPP has a single codec list, so retain only candidates available in
    // our Media Foundation engine. An external fallback is not the inline surface.
    let fallback = || {
        if std::env::current_exe()
            .ok()
            .is_some_and(|p| p.with_file_name("mpv").join("mpv.exe").is_file())
        {
            json!({"codecs":["h264"],"formats":["progressive","hls"]})
        } else {
            json!({"codecs":[],"formats":[]})
        }
    };
    let Ok(_apt) = init(COINIT_MULTITHREADED) else {
        return fallback();
    };
    // SAFETY: every successful startup is paired with shutdown; the engine
    // is released before shutting down Media Foundation on this worker.
    unsafe {
        if MFStartup(MF_VERSION, MFSTARTUP_FULL).is_err() {
            return fallback();
        }
        let result = engine_types();
        let _ = MFShutdown();
        result.unwrap_or_else(|_| fallback())
    }
}

fn engine_types() -> WinResult<Value> {
    unsafe {
        let mut attr = None;
        MFCreateAttributes(&mut attr, 2)?;
        let attr: IMFAttributes = attr.ok_or_else(windows::core::Error::empty)?;
        let callback: IMFMediaEngineNotify = Notify.into();
        attr.SetUnknown(&MF_MEDIA_ENGINE_CALLBACK, &callback)?;
        attr.SetUINT32(&MF_MEDIA_ENGINE_VIDEO_OUTPUT_FORMAT, 87)?; // DXGI_FORMAT_B8G8R8A8_UNORM
        let factory: IMFMediaEngineClassFactory =
            CoCreateInstance(&CLSID_MFMediaEngineClassFactory, None, CLSCTX_INPROC_SERVER)?;
        let engine = factory.CreateInstance(0, &attr)?;
        let supports = |mime: &str| {
            engine
                .CanPlayType(&BSTR::from(mime))
                .is_ok_and(|s| s != MF_MEDIA_ENGINE_CANPLAY_NOT_SUPPORTED)
        };
        let mut codecs = Vec::new();
        for (codec, profiles) in [
            ("h264", &["avc1.42E01E"][..]),
            ("hevc", &["hvc1.1.6.L93.B0", "hev1.1.6.L93.B0"][..]),
            ("av1", &["av01.0.04M.08"][..]),
        ] {
            if profiles
                .iter()
                .any(|profile| supports(&format!("video/mp4; codecs=\"{profile}, mp4a.40.2\"")))
            {
                codecs.push(codec);
            }
        }
        let hls = supports("application/vnd.apple.mpegurl") || supports("application/x-mpegURL");
        let _ = engine.Shutdown();
        if codecs.is_empty() {
            return Err(windows::core::Error::empty());
        }
        let mut formats = vec!["progressive"];
        if hls
            || std::env::current_exe()
                .ok()
                .is_some_and(|p| p.with_file_name("mpv").join("mpv.exe").is_file())
        {
            formats.push("hls");
        }
        Ok(json!({"codecs":codecs,"formats":formats}))
    }
}
