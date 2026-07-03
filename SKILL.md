---
name: chrome-devtools-autoallow
description: Auto-click Chrome's "Request Remote Debugging" Allow native dialog when using chrome-devtools MCP (--autoConnect mode). Invoke this skill when a chrome-devtools MCP tool call is hanging silently for several seconds (the typical symptom of Chrome waiting on the Allow dialog), or proactively when you're about to make multiple chrome-devtools MCP calls in a session. Triggers on requests like "chrome-devtools mcp is hanging", "list chrome tabs via mcp", "screenshot a website via chrome-devtools mcp", "use chrome-devtools mcp to scan a page", or any browser automation that will hit the chrome-devtools MCP server on this machine.
---

# Chrome DevTools Auto-Allow Watcher

## What this skill does

When MCP clients (--autoConnect mode) call `chrome-devtools-mcp` tools, Chrome pops a native "请求进行远程调试" (Request Remote Debugging) dialog. Chrome **does not remember authorization** — every new MCP client process gets a fresh dialog and silently hangs for 60s if not clicked.

The watcher script `C:\Users\84915\bin\auto-allow.ps1` polls for this dialog every 150ms, identifies it by UIAutomation markers (正文 must contain "Web" + 三个按钮 hex 字节匹配 "允许" `41 51 b8 8b` + "取消"), and physically clicks the "允许" button via SetForegroundWindow + SetCursorPos + SendInput + mouse_event fallback, with a retry-on-failure pass.

## When to invoke

Invoke this skill when a `chrome-devtools.*` MCP tool call is **hanging** (silent for several seconds with no response) — the most common cause on this machine is Chrome waiting on the native "请求进行远程调试" Allow dialog that `--autoConnect` mode always pops. Also invoke proactively if you're about to make multiple chrome-devtools MCP calls in a session and want one upfront Allow grant to cover them.

## Procedure

### 1. Verify prerequisites (one-time)

```powershell
Test-Path C:\Users\84915\bin\auto-allow.ps1
Test-Path C:\Users\84915\bin\autoallow.dll
Test-Path C:\Users\84915\bin\refs\UIAutomationClient.dll
Test-NetConnection 127.0.0.1 -Port 9222 -InformationLevel Quiet
```

All paths must return `True` and 9222 must be listening. If 9222 is NOT listening, tell the user: "Chrome 主进程没在监听 9222。请确认已进 `chrome://inspect/#remote-debugging` 勾上 'Allow remote debugging for this browser instance' 前的复选框，Chrome 主进程正在跑。如果是 chrome 状态机撤销了 listener（历史 Allow 弹窗被多次关闭导致），可能需要重启 Chrome 主进程。"

### 2. Start the watcher in the background

The order does NOT need to be "watcher first, MCP second" — chrome's ws upgrade will block waiting on the Allow dialog for 60+ seconds, which is plenty of time for the watcher to click it. So if a `chrome-devtools.*` call is already hanging, start the watcher NOW and it'll close the dialog within ~500ms; the MCP call then returns normally.

```powershell
Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','C:\Users\84915\bin\auto-allow.ps1','-Stay','-Seconds','60','-PollMs','150','-Log',"$env:TEMP\opencode\aa.log" -WindowStyle Hidden
```

### 3. (Optionally) make the MCP tool call now

If you haven't already called the chrome-devtools MCP tool, call it now (e.g., `list_pages`, `navigate_page`, …). When chrome pops the Allow dialog, the watcher auto-clicks "允许" within ~200ms and the MCP tool returns normally.

### 4. Confirm success

If the MCP tool returned data (`## Pages\n1: ... [selected]` etc.), the loop is working. If it still timed out or returned `Could not connect to Chrome` / `Could not find DevToolsActivePort`:

```powershell
Get-Content "$env:TEMP\opencode\aa.log" | Select-String -Pattern 'CLICKED|clicked but|not match'
```

Expected good log:
- `CLICKED Allow on HWND=... (window disappeared)` — watcher successfully clicked
- `clicked but HWND=... still visible` (then later `CLICKED Allow`) — first click missed (dialog not ready), second retry succeeded

If watcher log shows `not match (no 'Web' in text)` for every hwnd (i.e., no real Allow dialog was matched), the chrome dialog probably didn't appear. Check 9222 + DevToolsActivePort file (`%LOCALAPPDATA%\Google\Chrome\User Data\DevToolsActivePort`).

## Tweaks & limits

- **Mouse will briefly move**: The watcher uses real physical mouse events (`SetCursorPos + SendInput`). When a dialog appears, the cursor briefly hops to the "允许" button's center. Warn the user not to type/mouse during the 60s window if they mind the cursor jump.
- **Watcher lifetime is 60s by default**. For longer sessions pass `-Seconds 600` etc.
- **Do NOT change the watcher code** unless explicitly asked. See `~/.claude/CLAUDE.md` "Auto-Allow Watcher" 小节 for the实测 invariants that are easy to break (SetForegroundWindow+80ms sleep, SendInput + mouse_event fallback, retry-on-still-visible, byte-hex identifier, pre-compiled dll to dodge Add-Type cache bug).

## Files

All files in `C:\Users\84915\bin\`:
- `auto-allow.ps1` — watcher main script
- `auto-allow.cs` — C# source (for recompilation if needed)
- `autoallow.dll` — pre-compiled library; watcher loads via `Add-Type -Path`
- `refs\*.dll` — UIAutomationClient/Types/WindowsBase dlls (csc references)
- `scan-chrome-popups.ps1` — debug: list all Chrome_WidgetWin_1 windows with hwnd/pid/rect/title
- `close-popup.ps1` — debug: close one specific popup by hwnd (tries SendInput click on each button, then PostMessage WM_CLOSE fallback)
