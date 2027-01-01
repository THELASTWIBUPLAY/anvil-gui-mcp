//! Lapisan JSON-RPC 2.0 + spesifikasi MCP untuk anvil-gui-tools.

use serde_json::{Value, json};

use crate::gui::{self, UiActArgs, UiInspectArgs};

const SERVER_NAME: &str = "anvil-gui-tools";
const SERVER_VERSION: &str = "0.1.1";
const PROTOCOL_VERSION: &str = "2024-11-05";
const SUPPORTED_VERSIONS: [&str; 4] = ["2024-11-05", "2025-03-26", "2025-06-18", "2026-07-28"];

const PARSE_ERROR: i32 = -32700;
const INVALID_REQUEST: i32 = -32600;
const METHOD_NOT_FOUND: i32 = -32601;
const INVALID_PARAMS: i32 = -32602;

pub async fn handle_line(line: &str) -> Option<Value> {
    let clean = line.trim().trim_start_matches('\u{FEFF}');
    let msg: Value = match serde_json::from_str(clean) {
        Ok(v) => v,
        Err(e) => return Some(reply(None, Err(err_obj(PARSE_ERROR, &format!("JSON rusak: {e}"))))),
    };
    handle_message(msg).await
}

pub async fn handle_message(msg: Value) -> Option<Value> {
    if !msg.is_object() {
        return Some(reply(
            None,
            Err(err_obj(INVALID_REQUEST, "pesan JSON-RPC harus berupa objek")),
        ));
    }

    let id = msg.get("id").cloned();
    let is_notification = id.is_none();
    let jsonrpc = msg.get("jsonrpc").and_then(Value::as_str).unwrap_or("");
    let method = msg.get("method").and_then(Value::as_str);

    if jsonrpc != "2.0" {
        return Some(reply(
            id,
            Err(err_obj(INVALID_REQUEST, "field 'jsonrpc' harus \"2.0\"")),
        ));
    }
    let Some(method) = method else {
        return Some(reply(
            id,
            Err(err_obj(INVALID_REQUEST, "field 'method' tidak ada")),
        ));
    };
    let params = msg
        .get("params")
        .cloned()
        .unwrap_or_else(|| Value::Object(Default::default()));

    let res = match method {
        "initialize" => Ok(handle_initialize(&params)),
        m if is_notification && m.starts_with("notifications/") => Ok(Value::Null),
        "notifications/initialized" | "initialized" | "notifications/cancelled" => Ok(Value::Null),
        "ping" => Ok(json!({})),
        "tools/list" => Ok(tools_list()),
        "tools/call" => match handle_tool_call(&params).await {
            Ok(Ok(v)) => Ok(json!({ "content": [{ "type": "text", "text": v.to_string() }], "isError": false })),
            Ok(Err(msg)) => Ok(json!({ "content": [{ "type": "text", "text": msg }], "isError": true })),
            Err(rpc_err) => Err(rpc_err),
        },
        "resources/list" => Ok(json!({ "resources": [] })),
        "resources/templates/list" => Ok(json!({ "resourceTemplates": [] })),
        "prompts/list" => Ok(json!({ "prompts": [] })),
        other => Err(err_obj(METHOD_NOT_FOUND, &format!("metode tidak dikenal: {other}"))),
    };

    match res {
        Ok(v) if !is_notification => Some(reply(id, Ok(v))),
        Ok(_) => None,
        Err(e) => Some(reply(id, Err(e))),
    }
}

fn handle_initialize(params: &Value) -> Value {
    let requested = params.get("protocolVersion").and_then(Value::as_str);
    let negotiated = requested
        .filter(|v| SUPPORTED_VERSIONS.contains(v))
        .unwrap_or(PROTOCOL_VERSION);
    json!({
        "protocolVersion": negotiated,
        "capabilities": { "tools": { "listChanged": false } },
        "serverInfo": { "name": SERVER_NAME, "version": SERVER_VERSION },
        "instructions": "Alat kendali GUI desktop Windows (UI Automation + Win32): gunakan ui_windows untuk daftar aplikasi terbuka, ui_inspect untuk membaca elemen ber-id di jendela aktif/target, dan ui_act untuk focus, launch, click/double_click/right_click, type, hotkey, scroll, clipboard, atau screenshot.",
    })
}

fn err_obj(code: i32, message: &str) -> Value {
    json!({ "code": code, "message": message })
}

fn reply(id: Option<Value>, result: Result<Value, Value>) -> Value {
    let mut obj = serde_json::Map::new();
    obj.insert("jsonrpc".into(), json!("2.0"));
    obj.insert("id".into(), id.unwrap_or(Value::Null));
    match result {
        Ok(v) => {
            obj.insert("result".into(), v);
        }
        Err(e) => {
            obj.insert("error".into(), e);
        }
    }
    Value::Object(obj)
}

fn tools_list() -> Value {
    json!({
        "tools": [
            {
                "name": "ui_windows",
                "description": "Daftar jendela aplikasi desktop yang terbuka beserta hwnd, pid, process, title, bounds, dan status aktif.",
                "inputSchema": {
                    "type": "object",
                    "properties": {
                        "filter": { "type": "string", "description": "Filter opsional pada judul atau nama proses." },
                        "include_empty": { "type": "boolean", "description": "Sertakan jendela tanpa judul (bawaan false)." }
                    }
                }
            },
            {
                "name": "ui_inspect",
                "description": "Pindai pohon UI Automation jendela aktif atau target, kembalikan elemen bernomor (`id`), role, nama, nilai, dan bounds.",
                "inputSchema": {
                    "type": "object",
                    "properties": {
                        "target": { "type": "string", "description": "Judul/nama proses jendela (bawaan jendela aktif)." },
                        "hwnd": { "type": "integer", "description": "Handle HWND spesifik dari ui_windows." },
                        "filter": { "type": "string", "description": "Saring elemen berdasarkan nama/auto_id/role." },
                        "max_depth": { "type": "integer", "description": "Kedalaman maksimal pohon UI (1-20, bawaan 8)." },
                        "max_elements": { "type": "integer", "description": "Batas jumlah elemen (5-150, bawaan 65)." }
                    }
                }
            },
            {
                "name": "ui_act",
                "description": "Kendali aplikasi desktop: focus, minimize, maximize, restore, close_window, launch, click, double_click, right_click, type, hotkey, scroll, clipboard, screenshot, atau wait.",
                "inputSchema": {
                    "type": "object",
                    "properties": {
                        "action": { "type": "string", "description": "Nama aksi (focus|minimize|maximize|restore|close_window|launch|click|double_click|right_click|type|hotkey|scroll|clipboard|screenshot|wait)." },
                        "target": { "type": "string", "description": "id elemen (\"3\"), 'name:...', 'auto_id:...', judul/proses jendela, path app (launch), atau 'screen'/id/name:/auto_id:/judul (screenshot)." },
                        "hwnd": { "type": "integer", "description": "Handle HWND jendela target opsional." },
                        "text": { "type": "string", "description": "Teks input (type/clipboard) atau path output PNG (screenshot)." },
                        "keys": { "type": "string", "description": "Kombinasi tombol hotkey (mis. 'Ctrl+C', 'Alt+Tab', 'Win+R', 'Enter')." },
                        "x": { "type": "integer", "description": "Koordinat X piksel layar opsional." },
                        "y": { "type": "integer", "description": "Koordinat Y piksel layar opsional." },
                        "direction": { "type": "string", "description": "Arah scroll: 'down'|'up'|'left'|'right'." },
                        "clear": { "type": "boolean", "description": "Kirim Ctrl+A + Backspace sebelum type (bawaan false)." },
                        "submit": { "type": "boolean", "description": "Tekan Enter sesudah type (bawaan false)." },
                        "wait_ms": { "type": "integer", "description": "Durasi tunggu ms (wait/launch) atau jumlah guliran (scroll, 1-30)." },
                        "max_chars": { "type": "integer", "description": "Batas karakter output clipboard (bawaan 12000)." }
                    },
                    "required": ["action"]
                }
            }
        ]
    })
}

fn opt_i64(args: &Value, key: &str) -> Option<i64> {
    match args.get(key) {
        Some(Value::Number(n)) => n.as_i64().or_else(|| n.as_f64().map(|f| f as i64)),
        Some(Value::String(s)) => s.trim().parse::<i64>().ok(),
        _ => None,
    }
}

fn opt_bool(args: &Value, key: &str) -> Option<bool> {
    match args.get(key) {
        Some(Value::Bool(b)) => Some(*b),
        Some(Value::String(s)) => match s.trim().to_ascii_lowercase().as_str() {
            "true" | "1" | "yes" => Some(true),
            "false" | "0" | "no" => Some(false),
            _ => None,
        },
        _ => None,
    }
}

fn opt_target_str(args: &Value) -> Option<String> {
    args.get("target")
        .and_then(Value::as_str)
        .map(str::to_string)
        .or_else(|| opt_i64(args, "target").map(|n| n.to_string()))
}

async fn handle_tool_call(params: &Value) -> Result<Result<Value, String>, Value> {
    let name = params
        .get("name")
        .and_then(Value::as_str)
        .ok_or_else(|| err_obj(INVALID_PARAMS, "params.name tidak ada"))?;
    let args = params
        .get("arguments")
        .cloned()
        .unwrap_or_else(|| Value::Object(Default::default()));

    let outcome = match name {
        "ui_windows" => {
            let filter = args.get("filter").and_then(Value::as_str).map(str::to_string);
            let include_empty = opt_bool(&args, "include_empty").unwrap_or(false);
            gui::ui_windows(filter, include_empty).await
        }
        "ui_inspect" => {
            let target = opt_target_str(&args);
            let hwnd = opt_i64(&args, "hwnd");
            let filter = args.get("filter").and_then(Value::as_str).map(str::to_string);
            let max_depth = opt_i64(&args, "max_depth")
                .map(|v| v.clamp(1, 20) as usize)
                .unwrap_or(8);
            let max_elements = opt_i64(&args, "max_elements")
                .map(|v| v.clamp(5, 150) as usize)
                .unwrap_or(65);
            gui::ui_inspect(UiInspectArgs {
                target,
                hwnd,
                filter,
                max_depth,
                max_elements,
            })
            .await
        }
        "ui_act" => {
            let Some(action) = args.get("action").and_then(Value::as_str) else {
                return Ok(Err("arguments.action wajib diisi".to_string()));
            };
            let target = opt_target_str(&args);
            let hwnd = opt_i64(&args, "hwnd");
            let text = args.get("text").and_then(Value::as_str).map(str::to_string);
            let keys = args.get("keys").and_then(Value::as_str).map(str::to_string);
            let x = opt_i64(&args, "x");
            let y = opt_i64(&args, "y");
            let direction = args
                .get("direction")
                .and_then(Value::as_str)
                .map(str::to_string);
            let clear = opt_bool(&args, "clear").unwrap_or(false);
            let submit = opt_bool(&args, "submit").unwrap_or(false);
            let wait_ms = opt_i64(&args, "wait_ms");
            let max_chars = opt_i64(&args, "max_chars")
                .map(|v| v.clamp(500, 100_000) as usize)
                .unwrap_or(12_000);
            gui::ui_act(UiActArgs {
                action: action.to_string(),
                target,
                hwnd,
                text,
                keys,
                x,
                y,
                direction,
                clear,
                submit,
                wait_ms,
                max_chars,
            })
            .await
        }
        other => return Err(err_obj(METHOD_NOT_FOUND, &format!("alat tidak dikenal: {other}"))),
    };
    Ok(outcome)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn initialize_dan_daftar_tiga_alat_gui() {
        let init = handle_line(
            r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2026-07-28"}}"#,
        )
        .await
        .unwrap();
        assert_eq!(init["result"]["protocolVersion"], "2026-07-28");
        assert_eq!(init["result"]["serverInfo"]["name"], "anvil-gui-tools");
        assert_eq!(init["result"]["serverInfo"]["version"], "0.1.1");

        let list = handle_line(r#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
            .await
            .unwrap();
        let names: Vec<&str> = list["result"]["tools"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|t| t["name"].as_str())
            .collect();
        assert_eq!(names, vec!["ui_windows", "ui_inspect", "ui_act"]);
    }

    #[tokio::test]
    async fn validasi_parameter_ui_act() {
        let bad = handle_line(
            r#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"ui_act","arguments":{"action":"type"}}}"#,
        )
        .await
        .unwrap();
        assert_eq!(bad["result"]["isError"], true);

        let bad_act = handle_line(
            r#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"ui_act","arguments":{"action":"not_an_action"}}}"#,
        )
        .await
        .unwrap();
        assert_eq!(bad_act["result"]["isError"], true);

        let bom = handle_line("\u{FEFF}{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"ping\"}")
            .await
            .unwrap();
        assert_eq!(bom["id"], 5);
        assert_eq!(bom["result"], json!({}));
    }
}
