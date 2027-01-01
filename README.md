# anvil-gui-tools (`gui_mcp`)

Lightweight, token-frugal Windows Desktop GUI Automation MCP server built in Rust (`serde_json` + `tokio`) backed by a persistent DPI-aware Windows UI Automation + Win32 `SendInput` STA worker (`src/worker.ps1`, embedded at compile time).

## Tools (3)

- **`ui_windows(filter?, include_empty?)`** — Lists open top-level desktop windows with `hwnd`, `pid`, `process`, `title`, `bounds`, and active/minimized/maximized flags.
- **`ui_inspect(target?, hwnd?, filter?, max_depth?, max_elements?)`** — Walks the Windows UI Automation tree (bounded BFS) of the active or target window and returns numbered interactive elements and named containers (`Tree`, `Pane`, `ToolBar`, etc.) with `id`, `role`, `name`, `auto_id`, non-password `value`, `toggle`/`selected` state, and screen `bounds`.
- **`ui_act(action, target?, hwnd?, text?, keys?, x?, y?, direction?, clear?, submit?, wait_ms?, max_chars?)`** — Unified desktop control:
  - **Window lifecycle**: `focus`, `minimize`, `maximize`, `restore`, `close_window`, `launch`
  - **Mouse & UIA**: `click`, `double_click`, `right_click`, `scroll` (using element `id`, `name:...`, `auto_id:...`, or `x`/`y` screen pixels)
  - **Keyboard & Clipboard**: `type` (Unicode `SendInput`, optional UIA `ValuePattern` clear + `submit`), `hotkey` / `press_key` (e.g. `Ctrl+C`, `Ctrl+Shift+S`, `Alt+Tab`, `Win+R`, `Enter`, `Escape`, `F5`), `clipboard` (read/write)
  - **Visual & Timing**: `screenshot` (captures a specific element/panel by `id`/`name:`/`auto_id:`, target window, or `"screen"` as PNG saved to disk), `wait`

## Build & Test

```powershell
cargo test --offline --locked
cargo build --release --offline --locked
```

## Usage (MCP Stdio)

```json
{
  "mcpServers": {
    "anvil-gui-tools": {
      "command": "C:\\path\\to\\gui_mcp.exe",
      "args": ["--stdio"]
    }
  }
}
```
