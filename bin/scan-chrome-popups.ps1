Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$code = @"
using System;
using System.Collections;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Automation;

public static class Z {
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc p, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  public delegate bool EnumWindowsProc(IntPtr h, IntPtr l);
  public static ArrayList res = new ArrayList();
  static bool cb(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) return true;
    StringBuilder c = new StringBuilder(256);
    GetClassName(h, c, 256);
    if (c.ToString() != "Chrome_WidgetWin_1") return true;
    int pid;
    GetWindowThreadProcessId(h, out pid);
    RECT r;
    GetWindowRect(h, out r);
    AutomationElement e = AutomationElement.FromHandle(h);
    string t = e == null ? "<null>" : e.Current.Name;
    res.Add(String.Format("hwnd={0} pid={1} rect=({2},{3})x{4}x{5} title={6}", h.ToInt64(), pid, r.L, r.T, r.R - r.L, r.B - r.T, t));
    return true;
  }
  public static string[] Go() { res.Clear(); EnumWindows(new EnumWindowsProc(cb), IntPtr.Zero); return (string[])res.ToArray(typeof(string)); }
}
"@
$refs = @(
  [System.Reflection.Assembly]::LoadWithPartialName('UIAutomationClient').Location,
  [System.Reflection.Assembly]::LoadWithPartialName('UIAutomationTypes').Location,
  [System.Reflection.Assembly]::LoadWithPartialName('WindowsBase').Location
)
Add-Type -TypeDefinition $code -ReferencedAssemblies $refs -ErrorAction Stop
[Z]::Go()
