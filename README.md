# chrome-devtools-autoallow

[English](#english) | [中文](#中文)

---

<a id="english"></a>

## English

Auto-click the native "Request Remote Debugging" **Allow** dialog that Chrome pops when `chrome-devtools-mcp` (in `--autoConnect` mode) calls `list_pages` / `navigate_page` / `take_screenshot` / any tools that need a live Chrome connection.

Without this watcher, every new MCP client process (Claude Code, Codex, opencode, or any MCP-compatible agent) silently hangs for ~60s waiting on the dialog that **no one clicks**.

### Why this exists

Chrome 144+ added the `--autoConnect` mode to `chrome-devtools-mcp`: instead of the MCP server launching its own isolated Chrome, it connects to the user's **main** Chrome (with all login state / tabs / extensions). To do so, the user has to tick "Allow remote debugging for this browser instance" in `chrome://inspect/#remote-debugging`.

But ticking that checkbox is only half the story. Every time a new MCP client process initiates the WebSocket upgrade to Chrome, Chrome **pops a native HWND dialog** asking to allow that specific connection. Chrome **does not remember** this authorization — every new MCP process gets a fresh dialog and blocks on it.

The dialog is a native Win32 window (`Chrome_WidgetWin_1` class), not a DOM element. So:

- Browser extensions / userscripts can't reach it (it's not in any tab's DOM).
- `UIAutomation InvokePattern` is unsupported on Chrome's `MdTextButton` (returns `Unsupported pattern` / `ElementNotAvailableException`).
- Real physical mouse events (`SetCursorPos` + `SendInput` + mouse_event fallback) are the only way.

This watcher polls every 150ms for the dialog and physically clicks its "允许 / Allow" button.

### What it does

1. Win32 `EnumWindows` lists all visible `Chrome_WidgetWin_1` windows.
2. For each one, UIAutomation inspects its descendant Text + Button elements.
3. **Strict identification** — only treat as Allow dialog if:
   - Dialog body contains the text `Web` (filters out DevTools / Settings / Cookie-editor extension windows).
   - Buttons match the byte signature for "允许" (`41 51 b8 8b`) and "取消".
4. Find the "允许" button → `SetForegroundWindow(hwnd)` + 80ms wait → `SetCursorPos` to the button's center → `SendInput` (LEFTDOWN/LEFTUP) + `mouse_event` fallback.
5. **Retry once** if the dialog is still visible after the first click (Chrome's Material buttons sometimes return zero `BoundingRectangle` in the first ~150ms).

### Prerequisites

- Windows 10/11 (the script is PowerShell + Win32 API + .NET UIAutomation).
- Chrome 144+ stable (verified on Chrome 149).
- `chrome-devtools-mcp@1.4.0` (or compatible) in your MCP client config with `--autoConnect`.
- `chrome://inspect/#remote-debugging` "Allow remote debugging for this browser instance" checkbox ticked in your main Chrome.
- Port 9222 open in Windows Firewall for loopback (rule examples in the troubleshooting doc).
- PowerShell 5.1+ (runs fine on PowerShell 7 too).

### Quick install

```powershell
git clone https://github.com/changeworldBT/chrome-devtools-autoallow.git
cd chrome-devtools-autoallow\bin
.\restore-refs.ps1   # copies UIAutomation DLLs from local GAC to bin\refs\
.\build.ps1          # compiles autoallow.dll from auto-allow.cs
```

### Usage

Run the watcher in the background, then call any `chrome-devtools` MCP tool:

```powershell
# Start the watcher (background, 60s lifetime, polls every 150ms)
powershell -NoProfile -ExecutionPolicy Bypass -File C:\path\to\bin\auto-allow.ps1 -Stay -Seconds 60 -PollMs 150 -Log "$env:TEMP\aa.log" -WindowStyle Hidden

# Now call your chrome-devtools MCP tool — list_pages, navigate_page, take_screenshot, etc.
# Chrome pops the Allow dialog → watcher clicks it within ~200ms → MCP returns normally.
```

The order does NOT need to be "watcher first, MCP second". Chrome's WebSocket upgrade blocks for ~60 seconds waiting on the Allow dialog, which gives the watcher plenty of time to click it. So if your MCP tool is already hanging, start the watcher NOW and it will close the dialog within milliseconds.

### Install as a Claude Code / opencode skill (optional)

If you use Claude Code or opencode and want the agent to invoke the watcher automatically:

```powershell
# Claude Code
Copy-Item -Recurse chrome-devtools-autoallow C:\Users\<you>\.claude\skills\chrome-devtools-autoallow

# opencode (Codex-style agents)
Copy-Item -Recurse chrome-devtools-autoallow C:\Users\<you>\.agents\skills\chrome-devtools-autoallow
```

The bundled `SKILL.md` describes when/how the agent should invoke the watcher.

### Log inspection

```powershell
Get-Content "$env:TEMP\aa.log" | Select-String -Pattern 'CLICKED|clicked but|not match'
```

- `CLICKED Allow on HWND=... (window disappeared)` — successful click
- `clicked but HWND=... still visible` (then `CLICKED Allow`) — first click missed (dialog not ready), retry succeeded
- `HWND=... not match (no 'Web' in text)` / `(no 'allow' btn)` — strictly filtered out non-Allow Chrome windows

### Files

```
chrome-devtools-autoallow/
├── README.md                      This file (bilingual)
├── SKILL.md                       Skill description for Claude Code / opencode / agents
└── bin/
    ├── auto-allow.ps1             Watcher main script
    ├── auto-allow.cs              C# source (for recompilation)
    ├── autoallow.dll              Pre-compiled library — recompile with build.ps1
    ├── scan-chrome-popups.ps1     Debug: list all Chrome_WidgetWin_1 windows
    ├── close-popup.ps1            Debug: close one popup by hwnd (SendInput + WM_CLOSE fallback)
    ├── build.ps1                  Compile autoallow.dll via csc.exe
    ├── restore-refs.ps1          Copy UIAutomation DLLs from local GAC to bin\refs\
    └── refs/                      UIAutomationClient/Types/WindowsBase DLLs (gitignored)
```

### Caveats

- **Mouse will briefly move**: The watcher uses real physical mouse events. When a dialog appears, the cursor hops to the "允许" button's center for ~50ms. Don't type or mouse during the watcher window if you mind the cursor jump.
- **Watcher lifetime is `-Seconds` (default 60)**. For longer MCP sessions pass `-Seconds 600` etc.
- **One watcher per machine is enough**. It polls all `Chrome_WidgetWin_1` windows; multiple watchers will race-click the same dialog (collision-resistant but wasteful).
- **Don't modify the watcher code without reading the invariants** — see SKILL.md "核心技术点" or comments in `auto-allow.cs`. Six pieces are easy to break (SetForegroundWindow + 80ms sleep, SendInput + mouse_event fallback, retry-on-still-visible, byte-hex identifier, pre-compiled dll to dodge Add-Type cache bug, strict three-marker identification).

### License

MIT — see [LICENSE](LICENSE).

---

<a id="中文"></a>

## 中文

自动点击 chrome-devtools-mcp 在 `--autoConnect` 模式下调用 `list_pages` / `navigate_page` / `take_screenshot` 等工具时 Chrome 弹出的"请求进行远程调试"**允许**按钮。

没有这个 watcher，每个新 MCP 客户端进程（Claude Code、Codex、opencode 或任何 MCP 兼容 agent）都会在 chrome 等待 Allow 弹窗时 silent hang 60 秒。

### 为什么需要

Chrome 144+ 给 `chrome-devtools-mcp` 加了 `--autoConnect` 模式：MCP server 不再启动隔离 Chrome，而是连用户**主 Chrome**（带所有登录态/标签页/扩展）。要开启，用户需要在 `chrome://inspect/#remote-debugging` 勾上"Allow remote debugging for this browser instance"复选框。

但只勾复选框只完成了一半：每个新 MCP 客户端进程发起 WebSocket 握手时，Chrome 都会**弹一个 native HWND 对话框**要求授权本次连接。Chrome **不记忆这个授权** —— 每个新 MCP 进程都弹一个新弹窗，并卡在那等用户点。

这个弹窗是 Win32 native window（class `Chrome_WidgetWin_1`），不在任何 tab 的 DOM 里，所以：

- 浏览器扩展 / userscript 摸不到它（不在 DOM 里）。
- `UIAutomation InvokePattern` 在 Chrome 的 `MdTextButton` 上不支持（返回"不支持的图案" + `ElementNotAvailableException`）。
- 唯一可行：真物理鼠标事件（`SetCursorPos` + `SendInput` + mouse_event 兜底）。

这个 watcher 每 150ms 轮询一次，找到弹窗就物理点击"允许"按钮。

### 工作原理

1. Win32 `EnumWindows` 列出所有可见的 `Chrome_WidgetWin_1` 窗口。
2. 对每个窗口，UIAutomation 检查它的后代 Text + Button 元素。
3. **严格识别** —— 必须同时满足三个条件才认为是真 Allow 弹窗：
   - 弹窗正文包含 `Web` 字（过滤 DevTools / 设置 / Cookie 编辑器扩展等窗口）。
   - 按钮按字节 hex 匹配"允许"（`41 51 b8 8b`）和"取消"。
4. 找到"允许"按钮 → `SetForegroundWindow(hwnd)` + 80ms 切前台 → `SetCursorPos` 到按钮中心 → `SendInput`（LEFTDOWN/LEFTUP）+ `mouse_event` 兜底。
5. 如果第一次点完弹窗仍在，**重试一次**（chrome Material 按钮刚出现的 ~150ms 内 `BoundingRectangle` 偶为 0）。

### 前置要求

- Windows 10/11（脚本走 PowerShell + Win32 API + .NET UIAutomation）。
- Chrome 144+ stable（已实测 Chrome 149）。
- MCP 客户端配置 `chrome-devtools-mcp@1.4.0` 或兼容版本 + `--autoConnect` 参数。
- 在主 Chrome 的 `chrome://inspect/#remote-debugging` 勾上"Allow remote debugging for this browser instance"复选框。
- Windows 防火墙放通 9222 端口入站（loopback）。
- PowerShell 5.1+（PowerShell 7 也可）。

### 快速安装

```powershell
git clone https://github.com/changeworldBT/chrome-devtools-autoallow.git
cd chrome-devtools-autoallow\bin
.\restore-refs.ps1   # 从本地 GAC 拷贝 UIAutomation dll 到 bin\refs\
.\build.ps1          # 用 csc.exe 编译 autoallow.dll
```

### 使用方法

后台启 watcher 即可，然后调任何 `chrome-devtools` MCP 工具：

```powershell
# 启 watcher（后台、寿命 60s、每 150ms 轮询一次）
powershell -NoProfile -ExecutionPolicy Bypass -File C:\path\to\bin\auto-allow.ps1 -Stay -Seconds 60 -PollMs 150 -Log "$env:TEMP\aa.log" -WindowStyle Hidden

# 然后调 chrome-devtools MCP 工具 —— list_pages / navigate_page / take_screenshot 等
# chrome 弹 Allow 弹窗 → watcher 200ms 内点掉 → MCP 返回正常
```

**时序无关**：不需要"先起 watcher 再调 MCP"。chrome 的 ws 握手会 block ~60s 等 Allow 弹窗，这给了 watcher 充足时间。如果 MCP 工具已经卡住，**现在**启 watcher，watcher 会立即关掉弹窗 MCP 就拿到响应。

### 作为 Claude Code / opencode skill 安装（可选）

如果用 Claude Code 或 opencode，希望 agent 自动调用 watcher：

```powershell
# Claude Code
Copy-Item -Recurse chrome-devtools-autoallow C:\Users\<你>\.claude\skills\chrome-devtools-autoallow

# opencode（Codex 风格 agent）
Copy-Item -Recurse chrome-devtools-autoallow C:\Users\<你>\.agents\skills\chrome-devtools-autoallow
```

仓库附带的 `SKILL.md` 描述了 agent 何时、如何调 watcher。

### 日志检查

```powershell
Get-Content "$env:TEMP\aa.log" | Select-String -Pattern 'CLICKED|clicked but|not match'
```

- `CLICKED Allow on HWND=... (window disappeared)` —— 点击成功
- `clicked but HWND=... still visible`（紧跟 `CLICKED Allow`）—— 第一次没中（弹窗还没 ready），重试成功
- `HWND=... not match (no 'Web' in text)` / `(no 'allow' btn)` —— 严格识别过滤掉非 Allow 弹窗

### 文件清单

```
chrome-devtools-autoallow/
├── README.md                      本文件（中英双语）
├── SKILL.md                       Claude Code / opencode / agent 触发描述
└── bin/
    ├── auto-allow.ps1             watcher 主脚本
    ├── auto-allow.cs              C# 源码（便于重编译）
    ├── autoallow.dll              预编译产物 —— 用 build.ps1 重编
    ├── scan-chrome-popups.ps1     调试：列出所有 Chrome_WidgetWin_1 窗口
    ├── close-popup.ps1            调试：按 hwnd 关闭单弹窗（SendInput + WM_CLOSE 兜底）
    ├── build.ps1                  用 csc.exe 编译 autoallow.dll
    ├── restore-refs.ps1           从本地 GAC 拷 UIAutomation dll 到 bin\refs\
    └── refs/                      UIAutomationClient/Types/WindowsBase dll（gitignore）
```

### 注意事项

- **鼠标会瞬移**：watcher 用真物理鼠标事件，弹窗出现时光标会跳到"允许"按钮中心 ~50ms。介意的话在 watcher 寿命内别碰鼠标键盘。
- **watcher 寿命由 `-Seconds` 控制**（默认 60）。长 MCP 会话可传 `-Seconds 600`。
- **一台机一个 watcher 够了**。它轮询所有 Chrome_WidgetWin_1 窗口；多 watcher 会抢点同一弹窗（不会冲突但浪费）。
- **不要擅自改 watcher 代码** —— 改前先看 SKILL.md "核心技术点"或 `auto-allow.cs` 里的注释。六处 invariant 容易踩坏：SetForegroundWindow+80ms sleep、SendInput+mouse_event 兜底、二次 click 重试、字节 hex 识别、预编译 dll 走旁路绕 Add-Type cache bug、严格三 Marker 识别。

### License

MIT —— 见 [LICENSE](LICENSE)。
