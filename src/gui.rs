//! Jembatan Windows UI Automation + Win32 Input melalui worker PowerShell STA persisten.
//! Pada target non-Windows, modul tetap terkompilasi agar unit test RPC/validasi lintas platform.

use serde_json::{Value, json};

pub const VALID_ACTIONS: [&str; 15] = [
    "focus",
    "minimize",
    "maximize",
    "restore",
    "close_window",
    "launch",
    "click",
    "double_click",
    "right_click",
    "type",
    "hotkey",
    "scroll",
    "clipboard",
    "screenshot",
    "wait",
];

pub fn normalize_action(raw: &str) -> Result<String, String> {
    let act = raw.trim().to_ascii_lowercase();
    let canonical = match act.as_str() {
        "press_key" => "hotkey".to_string(),
        _ => act,
    };
    if VALID_ACTIONS.contains(&canonical.as_str()) {
        Ok(canonical)
    } else {
        Err(format!(
            "action '{raw}' tidak dikenal (pakai: {})",
            VALID_ACTIONS.join(", ")
        ))
    }
}

pub struct UiInspectArgs {
    pub target: Option<String>,
    pub hwnd: Option<i64>,
    pub filter: Option<String>,
    pub max_depth: usize,
    pub max_elements: usize,
}

pub struct UiActArgs {
    pub action: String,
    pub target: Option<String>,
    pub hwnd: Option<i64>,
    pub text: Option<String>,
    pub keys: Option<String>,
    pub x: Option<i64>,
    pub y: Option<i64>,
    pub direction: Option<String>,
    pub clear: bool,
    pub submit: bool,
    pub wait_ms: Option<i64>,
    pub max_chars: usize,
}

#[cfg(windows)]
mod imp {
    use std::fs;
    use std::io::{BufRead, BufReader, BufWriter, Read, Write};
    use std::path::PathBuf;
    use std::process::{Child, ChildStdin, Command, Stdio};
    use std::sync::mpsc::{self, Receiver};
    use std::sync::{Arc, Mutex, OnceLock};
    use std::time::Duration;

    use serde_json::Value;

    const WORKER_SCRIPT: &str = include_str!("worker.ps1");
    const WORKER_TIMEOUT: Duration = Duration::from_secs(25);
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    struct GuiWorker {
        child: Child,
        stdin: BufWriter<ChildStdin>,
        rx: Receiver<Result<String, String>>,
        script_path: PathBuf,
    }

    impl GuiWorker {
        fn spawn() -> Result<Self, String> {
            use std::os::windows::process::CommandExt;

            let script_path = std::env::temp_dir()
                .join(format!("anvil_gui_worker_{}.ps1", std::process::id()));
            fs::write(&script_path, WORKER_SCRIPT.as_bytes())
                .map_err(|e| format!("gagal menulis skrip worker GUI: {e}"))?;

            let mut child = match Command::new("powershell.exe")
                .args([
                    "-NoLogo",
                    "-NoProfile",
                    "-NonInteractive",
                    "-STA",
                    "-ExecutionPolicy",
                    "Bypass",
                    "-File",
                ])
                .arg(&script_path)
                .creation_flags(CREATE_NO_WINDOW)
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::piped())
                .spawn()
            {
                Ok(c) => c,
                Err(e) => {
                    let _ = fs::remove_file(&script_path);
                    return Err(format!("gagal menjalankan powershell.exe -STA: {e}"));
                }
            };

            let stdin = BufWriter::new(
                child
                    .stdin
                    .take()
                    .ok_or_else(|| "stdin worker tidak tersedia".to_string())?,
            );
            let stdout = child
                .stdout
                .take()
                .ok_or_else(|| "stdout worker tidak tersedia".to_string())?;
            let stderr_tail = Arc::new(Mutex::new(String::new()));
            if let Some(mut err_stream) = child.stderr.take() {
                let err_arc = Arc::clone(&stderr_tail);
                std::thread::spawn(move || {
                    let mut buf = Vec::new();
                    let _ = err_stream.read_to_end(&mut buf);
                    let txt = String::from_utf8_lossy(&buf).trim().to_string();
                    if let Ok(mut g) = err_arc.lock() {
                        *g = txt.chars().take(600).collect();
                    }
                });
            }

            let (tx, rx) = mpsc::channel();
            let err_for_eof = Arc::clone(&stderr_tail);
            std::thread::spawn(move || {
                let mut reader = BufReader::new(stdout);
                loop {
                    let mut line = String::new();
                    match reader.read_line(&mut line) {
                        Ok(0) => {
                            std::thread::sleep(Duration::from_millis(40));
                            let err_txt = err_for_eof
                                .lock()
                                .map(|g| g.clone())
                                .unwrap_or_default();
                            let msg = if err_txt.is_empty() {
                                "worker GUI berhenti tak terduga".to_string()
                            } else {
                                format!("worker GUI berhenti tak terduga: {err_txt}")
                            };
                            let _ = tx.send(Err(msg));
                            break;
                        }
                        Ok(_) => {
                            let trimmed = line.trim().to_string();
                            if !trimmed.is_empty() && tx.send(Ok(trimmed)).is_err() {
                                break;
                            }
                        }
                        Err(e) => {
                            let _ = tx.send(Err(format!("gagal baca output worker GUI: {e}")));
                            break;
                        }
                    }
                }
            });

            Ok(Self {
                child,
                stdin,
                rx,
                script_path,
            })
        }

        fn call(&mut self, req: &Value) -> Result<Value, String> {
            let line = req.to_string();
            self.stdin
                .write_all(line.as_bytes())
                .and_then(|_| self.stdin.write_all(b"\n"))
                .and_then(|_| self.stdin.flush())
                .map_err(|e| format!("gagal mengirim perintah ke worker GUI: {e}"))?;

            let raw = match self.rx.recv_timeout(WORKER_TIMEOUT) {
                Ok(Ok(s)) => s,
                Ok(Err(e)) => return Err(e),
                Err(_) => return Err("timeout menunggu respons Windows UI Automation (25s)".into()),
            };

            let v: Value = serde_json::from_str(&raw)
                .map_err(|e| format!("respons worker GUI bukan JSON valid ({e}): {raw}"))?;
            if v.get("ok").and_then(Value::as_bool) != Some(true) {
                let msg = v
                    .get("error")
                    .and_then(Value::as_str)
                    .unwrap_or("operasi GUI gagal");
                return Err(msg.to_string());
            }
            Ok(v)
        }
    }

    impl Drop for GuiWorker {
        fn drop(&mut self) {
            let _ = self.child.kill();
            let _ = self.child.wait();
            let _ = fs::remove_file(&self.script_path);
        }
    }

    static WORKER: OnceLock<Mutex<Option<GuiWorker>>> = OnceLock::new();

    fn worker_slot() -> &'static Mutex<Option<GuiWorker>> {
        WORKER.get_or_init(|| Mutex::new(None))
    }

    pub fn call_worker_blocking(req: Value) -> Result<Value, String> {
        let mut guard = worker_slot()
            .lock()
            .map_err(|_| "lock worker GUI rusak".to_string())?;
        if guard.is_none() {
            *guard = Some(GuiWorker::spawn()?);
        }
        let res = guard.as_mut().unwrap().call(&req);
        if res.is_err() {
            // Jika worker mati atau timeout, bersihkan agar panggilan berikutnya spawn ulang bersih.
            let alive = guard
                .as_mut()
                .and_then(|w| w.child.try_wait().ok().flatten())
                .is_none();
            if !alive || matches!(&res, Err(e) if e.contains("timeout") || e.contains("berhenti")) {
                *guard = None;
            }
        }
        res
    }

    pub fn shutdown() {
        if let Some(m) = WORKER.get() {
            if let Ok(mut guard) = m.lock() {
                *guard = None;
            }
        }
    }

    pub fn strip_ok_field(mut v: Value) -> Value {
        if let Some(obj) = v.as_object_mut() {
            obj.remove("ok");
        }
        v
    }

    pub fn ensure_ok_resp(v: Value) -> Value {
        strip_ok_field(v)
    }

    #[cfg(test)]
    pub fn build_ping() -> Value {
        serde_json::json!({ "cmd": "ping" })
    }
}

pub async fn ui_windows(filter: Option<String>, include_empty: bool) -> Result<Value, String> {
    #[cfg(windows)]
    {
        let req = json!({
            "cmd": "windows",
            "filter": filter,
            "include_empty": include_empty,
        });
        let resp = tokio::task::spawn_blocking(move || imp::call_worker_blocking(req))
            .await
            .map_err(|e| format!("task ui_windows gagal: {e}"))??;
        Ok(imp::ensure_ok_resp(resp))
    }
    #[cfg(not(windows))]
    {
        let _ = (filter, include_empty);
        Err("ui_windows hanya didukung di Windows".into())
    }
}

pub async fn ui_inspect(args: UiInspectArgs) -> Result<Value, String> {
    #[cfg(windows)]
    {
        let req = json!({
            "cmd": "inspect",
            "target": args.target,
            "hwnd": args.hwnd,
            "filter": args.filter,
            "max_depth": args.max_depth.clamp(1, 20),
            "max_elements": args.max_elements.clamp(5, 150),
        });
        let resp = tokio::task::spawn_blocking(move || imp::call_worker_blocking(req))
            .await
            .map_err(|e| format!("task ui_inspect gagal: {e}"))??;
        Ok(imp::ensure_ok_resp(resp))
    }
    #[cfg(not(windows))]
    {
        let _ = args;
        Err("ui_inspect hanya didukung di Windows".into())
    }
}

pub async fn ui_act(args: UiActArgs) -> Result<Value, String> {
    let canonical = normalize_action(&args.action)?;
    if canonical == "type" && args.text.is_none() {
        return Err("parameter 'text' wajib diisi untuk action='type'".into());
    }
    if canonical == "hotkey"
        && args.keys.as_deref().unwrap_or("").trim().is_empty()
        && args.text.as_deref().unwrap_or("").trim().is_empty()
        && args.target.as_deref().unwrap_or("").trim().is_empty()
    {
        return Err("parameter 'keys' (mis. 'Ctrl+C') wajib diisi untuk action='hotkey'".into());
    }

    #[cfg(windows)]
    {
        let req = json!({
            "cmd": "act",
            "action": canonical,
            "target": args.target,
            "hwnd": args.hwnd,
            "text": args.text,
            "keys": args.keys,
            "x": args.x,
            "y": args.y,
            "direction": args.direction,
            "clear": args.clear,
            "submit": args.submit,
            "wait_ms": args.wait_ms,
            "max_chars": args.max_chars.clamp(500, 100_000),
        });
        let resp = tokio::task::spawn_blocking(move || imp::call_worker_blocking(req))
            .await
            .map_err(|e| format!("task ui_act gagal: {e}"))??;
        Ok(imp::ensure_ok_resp(resp))
    }
    #[cfg(not(windows))]
    {
        Err("ui_act hanya didukung di Windows".into())
    }
}

pub fn shutdown() {
    #[cfg(windows)]
    imp::shutdown();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validasi_action_dan_alias() {
        assert_eq!(normalize_action("Click").unwrap(), "click");
        assert_eq!(normalize_action("press_key").unwrap(), "hotkey");
        assert_eq!(normalize_action("SCREENSHOT").unwrap(), "screenshot");
        assert!(normalize_action("unknown_action").is_err());
    }

    #[cfg(windows)]
    #[test]
    fn worker_windows_bisa_enumerate_jendela() {
        let pong = imp::call_worker_blocking(imp::build_ping()).unwrap();
        assert_eq!(pong["pong"], true);
        let wins = imp::call_worker_blocking(json!({
            "cmd": "windows",
            "filter": null,
            "include_empty": true
        }))
        .unwrap();
        assert_eq!(wins["ok"], true);
        assert!(wins["windows"].is_array());
        imp::shutdown();
    }
}
