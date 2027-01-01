//! Server MCP stdio untuk kendali GUI desktop Windows (anvil-gui-tools).
//!
//! Jalankan:
//!   gui_mcp.exe [--stdio]

mod gui;
mod rpc;

#[tokio::main]
async fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a == "--help" || a == "-h") {
        println!("Penggunaan: gui_mcp.exe [--stdio]");
        return;
    }

    for arg in args.iter().skip(1) {
        if arg != "--stdio" {
            eprintln!("error: argumen tidak dikenal: '{arg}' (pakai --help)");
            std::process::exit(2);
        }
    }

    run_stdio().await;
    gui::shutdown();
}

async fn run_stdio() {
    use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};

    let mut lines = BufReader::new(tokio::io::stdin()).lines();
    let mut out = tokio::io::stdout();
    loop {
        match lines.next_line().await {
            Ok(Some(line)) => {
                let line = line.trim().to_string();
                if line.is_empty() {
                    continue;
                }
                if let Some(v) = rpc::handle_line(&line).await {
                    let mut s = v.to_string();
                    s.push('\n');
                    if out.write_all(s.as_bytes()).await.is_err() {
                        break;
                    }
                    let _ = out.flush().await;
                }
            }
            Ok(None) => break,
            Err(_) => break,
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn valid_actions_tidak_kosong() {
        assert!(crate::gui::VALID_ACTIONS.contains(&"click"));
        assert!(crate::gui::VALID_ACTIONS.contains(&"screenshot"));
    }
}
