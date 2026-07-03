param([int64]$Hwnd, [switch]$Verbose)
$code = @"
using System;
using System.Runtime.InteropServices;
using System.Windows.Automation;
public class C {
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCapture(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ReleaseCapture();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint c, IntPtr ex);
  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int v);
  [DllImport("user32.dll")] public static extern uint SendInput(uint c, INPUT[] p, int s);
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public MOUSEINPUT mi; }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT {
    public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo;
  }
  public static void ClickSendInput(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(20);
    INPUT[] ins = new INPUT[2];
    ins[0].type = 0; ins[0].mi.dwFlags = 0x0002;
    ins[1].type = 0; ins[1].mi.dwFlags = 0x0004;
    SendInput(2, ins, Marshal.SizeOf(typeof(INPUT)));
  }
}
"@
$refs = @([System.Reflection.Assembly]::LoadWithPartialName('UIAutomationClient').Location,[System.Reflection.Assembly]::LoadWithPartialName('UIAutomationTypes').Location,[System.Reflection.Assembly]::LoadWithPartialName('WindowsBase').Location)
Add-Type -TypeDefinition $code -ReferencedAssemblies $refs -ErrorAction SilentlyContinue

Add-Type -AssemblyName UIAutomationClient
$h = [IntPtr]$Hwnd
Write-Host "target hwnd=$Hwnd"
[C]::SetForegroundWindow($h) | Out-Null; Start-Sleep -Milliseconds 80

$el = [System.Windows.Automation.AutomationElement]::FromHandle($h)
if (-not $el) { Write-Host "no element"; exit 1 }
Write-Host "Dialog name: $($el.Current.Name)"
Write-Host "Dialog cls: $($el.Current.ClassName)"
$btns = $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::Button)))
$txts = $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::Text)))
Write-Host "Texts:"
foreach ($t in $txts) { Write-Host "  '$($t.Current.Name)'" }
Write-Host "Buttons ($($btns.Count)):"
foreach ($b in $btns) {
  $barr = [System.Text.Encoding]::Unicode.GetBytes($b.Current.Name)
  $hex = ($barr | ForEach-Object { '{0:x2}' -f $_ }) -join ' '
  $r = $b.Current.BoundingRectangle
  Write-Host "  name='$($b.Current.Name)' hex=$hex rect=($($r.X),$($r.Y))x($($r.Width)x$($r.Height)) cls='$($b.Current.ClassName)' autoid='$($b.Current.AutomationId)'"
}

# Find Allow button by byte signature 41 51 b8 8b
$allowBtn = $null
foreach ($b in $btns) {
  $barr = [System.Text.Encoding]::Unicode.GetBytes($b.Current.Name)
  if ($barr.Length -eq 4 -and $barr[0] -eq 0x41 -and $barr[1] -eq 0x51 -and $barr[2] -eq 0xb8 -and $barr[3] -eq 0x8b) { $allowBtn = $b; break }
}
if (-not $allowBtn) {
  # Maybe single-byte ("+") if Chinese key differs
  Write-Host "No Chinese 'allow' button (5141 8bb8). Trying by ordering (3rd button = 允许)"
  if ($btns.Count -ge 2) { $allowBtn = $btns[1] }
}
if (-not $allowBtn) { Write-Host "giving up"; exit 1 }

$r = $allowBtn.Current.BoundingRectangle
$cx = [int]($r.X + $r.Width/2)
$cy = [int]($r.Y + $r.Height/2)
Write-Host "Allow button centre=($cx,$cy)"

# Now try multiple click mechanisms, one at a time, with re-scan between
$tries = @(
  @{Name='SendInput'; Action = { [C]::ClickSendInput($cx, $cy) }},
  @{Name='mouse_event'; Action = {
      [C]::SetCursorPos($cx, $cy) | Out-Null
      Start-Sleep -Milliseconds 30
      [C]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
      Start-Sleep -Milliseconds 30
      [C]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
  }},
  @{Name='PostMessage WM_LBUTTONDOWN+UP'; Action = {
      $child = $allowBtn  # we don't have button hwnd easily; use hwnd window instead
      [C]::PostMessage($h, 0x0201, [IntPtr]::Zero, [IntPtr](($cy -shl 16) -bor $cx)) | Out-Null
      Start-Sleep -Milliseconds 30
      [C]::PostMessage($h, 0x0202, [IntPtr]::Zero, [IntPtr](($cy -shl 16) -bor $cx)) | Out-Null
  }}
)

foreach ($t in $tries) {
  Write-Host "=== TRY $($t.Name) ==="
  & $t.Action
  Start-Sleep -Milliseconds 400
  $still = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  if (-not $still) {
    Write-Host ">> $($t.Name) closed the dialog!"
    exit 0
  }
  Write-Host "still open after $($t.Name)"
}

Write-Host "All click methods failed -- PostMessage WM_CLOSE as final fallback"
[C]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
Start-Sleep -Milliseconds 300
$still = [System.Windows.Automation.AutomationElement]::FromHandle($h)
if (-not $still) { Write-Host "WM_CLOSE worked" } else { Write-Host "even WM_CLOSE failed" }
