//! Host smoke tests on Linux may use NSH GTK with GStreamer. Do not make
//! Windows playback claims (or register made-up codecs) in headless tests.
use serde_json::{json, Value};
use std::process::{Command, Stdio};

pub(super) fn capabilities() -> Value {
    fn installed(element: &str) -> bool {
        Command::new("gst-inspect-1.0")
            .args(["--exists", element])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success())
    }
    let mut codecs = Vec::new();
    let mut formats = Vec::new();
    if installed("qtdemux") && (installed("avdec_aac") || installed("faad")) {
        for (codec, decoders) in [
            ("h264", &["avdec_h264", "openh264dec", "vah264dec"][..]),
            ("hevc", &["avdec_h265", "vah265dec"][..]),
            ("av1", &["dav1ddec", "av1dec", "avdec_av1"][..]),
        ] {
            if decoders.iter().any(|d| installed(d)) {
                codecs.push(codec);
            }
        }
        if !codecs.is_empty() {
            formats.push("progressive");
            if installed("tsdemux") && (installed("hlsdemux2") || installed("hlsdemux")) {
                formats.push("hls");
            }
        }
    }
    json!({"codecs":codecs,"formats":formats})
}
