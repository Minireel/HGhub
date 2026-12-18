//! Exercise the actual executable, including pipe encoding, process restarts,
//! the patched HPP QuickJS runtime and the same dispatcher the NSH shell calls.
use serde_json::{json, Value};
use std::{
    fs,
    io::{BufRead, BufReader, Write},
    path::Path,
    process::{Child, ChildStdout, Command, Stdio},
    time::Duration,
};
use tempfile::tempdir;

struct Broker {
    process: Child,
    output: BufReader<ChildStdout>,
    serial: u64,
}
impl Broker {
    fn start(dir: &Path) -> Self {
        let mut process = Command::new(env!("CARGO_BIN_EXE_hghub-broker"))
            .env("HG_NSH_DATA_DIR", dir)
            .env_remove("HGHUB_STRICT")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let output = BufReader::new(process.stdout.take().unwrap());
        Self {
            process,
            output,
            serial: 0,
        }
    }
    fn send(&mut self, command: &str, args: Value) -> u64 {
        self.serial += 1;
        let request = json!({"id":self.serial,"command":command,"args":args});
        writeln!(self.process.stdin.as_mut().unwrap(), "{request}").unwrap();
        self.serial
    }
    fn receive(&mut self) -> Value {
        let mut line = String::new();
        self.output.read_line(&mut line).unwrap();
        serde_json::from_str(&line).unwrap()
    }
    fn reply(&mut self, command: &str, args: Value) -> Value {
        let id = self.send(command, args);
        let response = self.receive();
        assert_eq!(response["id"], id, "{response}");
        response
    }
    fn invoke(&mut self, command: &str, args: Value) -> Value {
        let response = self.reply(command, args);
        assert_eq!(response["ok"], true, "{response}");
        response["data"].clone()
    }
    fn hpp(&mut self, action: &str, params: Value) -> Value {
        self.invoke("hpp_manage", json!({"action":action,"params":params}))
    }
}
impl Drop for Broker {
    fn drop(&mut self) {
        self.process.stdin.take();
        if std::thread::panicking() {
            let _ = self.process.kill();
        }
        let outcome = self.process.wait().unwrap();
        if !std::thread::panicking() {
            assert!(outcome.success());
        }
    }
}
#[test]
fn startup_prefs_and_exclusive_portable_profile() {
    let root = tempdir().unwrap();
    let dir = root.path().join("带 空格 🎬");
    let mut first = Broker::start(&dir);
    assert_eq!(first.invoke("app_boot", json!({}))["strict_security"], true);
    let mut duplicate = Broker::start(&dir);
    assert_eq!(
        duplicate.reply("prefs_get", json!({}))["error"]["code"],
        "INTERNAL"
    );
    drop(duplicate);
    for i in 0..8 {
        first.send(
            "prefs_set",
            json!({"key":"theme","value":format!("主题{i}")}),
        );
    }
    for i in 0..8 {
        assert_eq!(first.receive()["data"]["theme"], format!("主题{i}"));
    }
    assert_eq!(first.invoke("security_set", json!({"strict":false})), false);
    drop(first);
    let mut restarted = Broker::start(&dir);
    assert_eq!(
        restarted.invoke("app_boot", json!({}))["strict_security"],
        false
    );
    assert_eq!(restarted.invoke("prefs_get", json!({}))["theme"], "主题7");
    drop(restarted);
    fs::write(dir.join("preferences.json"), "corrupt").unwrap();
    let mut recovered = Broker::start(&dir);
    assert_eq!(recovered.invoke("prefs_get", json!({})), json!({}));
    assert!(fs::read_dir(&dir).unwrap().flatten().any(|e| {
        e.file_name()
            .to_string_lossy()
            .contains("preferences.invalid-")
            && fs::read(e.path()).unwrap() == b"corrupt"
    }));
}
#[test]
fn actual_plugin_large_frame_unicode_errors_and_cancellation() {
    let dir = tempdir().unwrap();
    let mut b = Broker::start(dir.path());
    let media = b.invoke("media_capabilities", json!({}));
    assert!(media["formats"].is_array() && media["codecs"].is_array());
    b.hpp("host.media.configure", media);
    // The original user-facing plugin protocol with an asynchronous test operation.
    let mut script = include_str!("../../core/hpp/tests/fixtures/plugin-hello.js").replace(
        "search(){return",
        "async search(){await new Promise(r=>setTimeout(r,9000)); return",
    );
    script.push_str("//");
    script.push_str(&"x".repeat(1024 * 1024));
    let imported = b.hpp("import", json!({"code":script}));
    assert_eq!(imported["status"], "ready", "{imported}");
    let id = "example.hello";
    let detail = b.hpp(
        "call",
        json!({"id":id,"method":"media.getDetail","args":{"id":"demo"},"requestId":"good"}),
    );
    assert_eq!(detail["title"], "示例短片");
    let failure=b.reply("hpp_manage",json!({"action":"call","params":{"id":id,"method":"media.getDetail","args":{"id":"missing"},"requestId":"bad"}}));
    assert_eq!(failure["error"]["code"], "NOT_FOUND");
    let pending=b.send("hpp_manage",json!({"action":"call","params":{"id":id,"method":"search.search","args":{"keyword":"示例"},"requestId":"long"}}));
    std::thread::sleep(Duration::from_millis(200));
    let stop = b.send(
        "hpp_manage",
        json!({"action":"cancel","params":{"requestId":"long"}}),
    );
    let replies = [b.receive(), b.receive()];
    assert!(
        replies.iter().any(|r| r["id"] == stop && r["ok"] == true),
        "{replies:?}"
    );
    assert!(
        replies
            .iter()
            .any(|r| r["id"] == pending && r["error"]["code"] == "CANCELLED"),
        "{replies:?}"
    );
    assert_eq!(b.hpp("list", json!({}))[0]["meta"]["id"], id);
}
#[test]
fn invalid_and_oversized_frame_isolated() {
    let dir = tempdir().unwrap();
    let mut b = Broker::start(dir.path());
    let stdin = b.process.stdin.as_mut().unwrap();
    writeln!(stdin, "not json").unwrap();
    let _ = stdin;
    assert_eq!(b.receive()["error"]["code"], "INVALID_ARGUMENT");
    let stdin = b.process.stdin.as_mut().unwrap();
    stdin.write_all(&vec![b'x'; 16 * 1024 * 1024 + 10]).unwrap();
    stdin.write_all(b"\n").unwrap();
    assert_eq!(b.receive()["error"]["code"], "INVALID_ARGUMENT");
    assert_eq!(
        b.reply("arbitrary_shell", json!({}))["error"]["code"],
        "UNSUPPORTED"
    );
    assert_eq!(b.hpp("list", json!({})), json!([]));
}
