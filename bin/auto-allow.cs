using System;
using System.Collections;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Automation;

public static class AutoAllow {
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);

  static ArrayList _result = new ArrayList();
  static bool _cb(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) return true;
    StringBuilder c = new StringBuilder(256);
    GetClassNameW(h, c, 256);
    if (c.ToString() != "Chrome_WidgetWin_1") return true;
    int pid;
    GetWindowThreadProcessId(h, out pid);
    RECT r;
    GetWindowRect(h, out r);
    int w = r.Right - r.Left;
    int hh = r.Bottom - r.Top;
    if (r.Left >= 0 && r.Top >= 0 && w > 0 && w < 1200 && hh > 0 && hh < 800) {
      _result.Add(h.ToInt64());
    }
    return true;
  }

  public static long[] GetPopupHwnds() {
    _result.Clear();
    EnumWindows(new EnumProc(_cb), IntPtr.Zero);
    long[] arr = new long[_result.Count];
    _result.CopyTo(arr, 0);
    return arr;
  }

  public static long FindAndClickAllow(long hwndInt64) {
    try {
      IntPtr hwnd = new IntPtr(hwndInt64);
      AutomationElement el = AutomationElement.FromHandle(hwnd);
      if (el == null) return 0;
      PropertyCondition btnCond = new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Button);
      PropertyCondition txtCond = new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Text);
      AutomationElementCollection btns = el.FindAll(TreeScope.Descendants, btnCond);
      AutomationElementCollection txts = el.FindAll(TreeScope.Descendants, txtCond);
      System.Text.StringBuilder sb = new System.Text.StringBuilder();
      foreach (AutomationElement t in txts) { sb.Append(t.Current.Name); sb.Append(" | "); }
      string all = sb.ToString();
      System.Text.StringBuilder bsb = new System.Text.StringBuilder();
      foreach (AutomationElement b in btns) { bsb.Append(b.Current.Name); bsb.Append(" | "); }
      string btnnames = bsb.ToString();
      // 严格识别：Allow 弹窗正文含 "Web" 且按钮三件套 "在"设置"中关闭"/"允许"/"取消"
      // 只看 "Cookie" 会误判密码/Cookie 编辑器扩展窗口
      // 严格识别 (2026-07-05 修): Accept BOTH弹窗 marker:
      //   (a) 旧 chrome: 正文含 "Web"
      //   (b) 新 chrome (M144+): 弹窗标题/正文为 "要允许远程调试吗？" — 不含 Web
      // 严格识别 (2026-07-05 修): Accept Both弹窗 marker:
      //   旧 chrome: 正文含 "Web"; 新 chrome (M144+): 标题为 "要允许远程调试吗?" 不含 Web
      if (!(all.Contains("Web") || all.Contains("\u8fdc\u7a0b\u8c03\u8bd5"))) return -200;  // 远程调试 (含旧 Web 或新 "远程调试")
      if (!btnnames.Contains("\u5141\u8bb8")) return -201;  // 允许
      if (!btnnames.Contains("\u53d6\u6d88")) return -202;  // 取消
      string allowLabel = "\u5141\u8bb8";
      foreach (AutomationElement b in btns) {
          if (b.Current.Name == allowLabel) {
            // 真物理鼠标点击按钮中心——InvokePattern / SendKeys 都被 Chrome 拒绝，必须真物理事件
            System.Windows.Rect r = b.Current.BoundingRectangle;
            int cx = (int)(r.X + r.Width / 2);
            int cy = (int)(r.Y + r.Height / 2);
            // 极短延迟让按钮坐标稳定（弹窗刚出现时 BoundingRectangle 偶尔为 0 或未 ready）
            if (r.Width <= 0 || r.Height <= 0) {
              System.Threading.Thread.Sleep(150);
              r = b.Current.BoundingRectangle;
              cx = (int)(r.X + r.Width / 2);
              cy = (int)(r.Y + r.Height / 2);
            }
            // 先窗口前置再点击，否则 Chrome 主进程非前台时点击事件不被处理
            SetForegroundWindow(hwnd);
            System.Threading.Thread.Sleep(80);
            ClickAt(cx, cy);
            System.Threading.Thread.Sleep(150);
            bool stillHere = IsWindowVisible(hwnd);
            // 如果点完后仍可见，作为辅助手段再点一次（第二次 click 通常已 ready）
            if (stillHere) {
              ClickAt(cx, cy);
              System.Threading.Thread.Sleep(200);
              stillHere = IsWindowVisible(hwnd);
            }
            return stillHere ? 2 : 1;
          }
      }
      return 0;
    } catch (Exception) { return -100; }
  }

  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint cButtons, IntPtr dwExtraInfo);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern uint SendInput(uint c, INPUT[] p, int size);
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public MOUSEINPUT mi; }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT {
    public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo;
  }
  public static void ClickAt(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(20);
    INPUT[] ins = new INPUT[2];
    ins[0].type = 0; ins[0].mi.dwFlags = 0x0002;
    ins[1].type = 0; ins[1].mi.dwFlags = 0x0004;
    SendInput(2, ins, Marshal.SizeOf(typeof(INPUT)));
    // fallback to mouse_event in case SendInput is silently dropped (UIPI)
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(20);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
}
