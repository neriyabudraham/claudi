// Win: the parts of Windows that .NET has no words for.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace Claudi;

public static class Win {
  [StructLayout(LayoutKind.Sequential)] public struct Pt { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct Box { public int L, T, R, B; public Rectangle Rect => Rectangle.FromLTRB(L, T, R, B); }
  [StructLayout(LayoutKind.Sequential)] struct MouseIn { public int x, y; public uint data, flags, time; public UIntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct KeyIn { public ushort vk, scan; public uint flags, time; public UIntPtr extra; }
  [StructLayout(LayoutKind.Explicit)] struct Either { [FieldOffset(0)] public MouseIn m; [FieldOffset(0)] public KeyIn k; }
  [StructLayout(LayoutKind.Sequential)] struct Input { public uint type; public Either u; }
  delegate bool Each(IntPtr h, IntPtr p);

  [DllImport("user32")] static extern uint SendInput(uint n, Input[] a, int size);
  [DllImport("user32")] static extern bool GetCursorPos(out Pt p);
  [DllImport("user32")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32")] static extern bool ShowWindow(IntPtr h, int how);
  [DllImport("user32")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32")] static extern bool EnumWindows(Each f, IntPtr p);
  [DllImport("user32")] static extern bool GetWindowRect(IntPtr h, out Box b);
  [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32")] static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("kernel32")] static extern uint GetCurrentThreadId();
  [DllImport("user32", EntryPoint = "GetWindowLong")] static extern int GetLong(IntPtr h, int i);
  [DllImport("user32", EntryPoint = "SetWindowLong")] static extern int SetLong(IntPtr h, int i, int v);
  [DllImport("user32")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint flags);
  [DllImport("user32")] static extern bool SetWindowDisplayAffinity(IntPtr h, uint a);
  [DllImport("user32")] static extern uint MapVirtualKey(uint c, uint how);
  [DllImport("user32")] static extern int GetSystemMetrics(int i);
  [DllImport("user32")] static extern IntPtr OpenInputDesktop(uint f, bool inherit, uint access);
  [DllImport("user32")] static extern bool CloseDesktop(IntPtr h);
  [DllImport("user32")] public static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
  [DllImport("user32")] public static extern bool UnregisterHotKey(IntPtr h, int id);
  [DllImport("dwmapi")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int size);
  /// <summary>The title bar in the colour of the window. Windows that does not know it leaves the bar as it was.</summary>
  public static void Dark(IntPtr h) { var on = 1; if (DwmSetWindowAttribute(h, 20, ref on, 4) != 0) DwmSetWindowAttribute(h, 19, ref on, 4); }
  [DllImport("dwmapi")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);
  [DllImport("dwmapi", EntryPoint = "DwmGetWindowAttribute")] static extern int DwmFrame(IntPtr h, int a, out Box v, int size);
  [DllImport("kernel32", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
  [DllImport("kernel32")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, uint f, StringBuilder s, ref int n);
  [DllImport("advapi32", SetLastError = true)] static extern bool OpenProcessToken(IntPtr p, uint access, out IntPtr t);
  [DllImport("advapi32")] static extern bool GetTokenInformation(IntPtr t, int what, out int v, int size, out int got);

  // ---- windows
  public static IntPtr Foreground => GetForegroundWindow();
  public static bool Alive(IntPtr h) => IsWindow(h);
  public static string Title(IntPtr h) { var b = new StringBuilder(512); GetWindowText(h, b, 512); return b.ToString(); }
  public static string Class(IntPtr h) { var b = new StringBuilder(256); GetClassName(h, b, 256); return b.ToString(); }
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint how);
  /// <summary>The window a small one belongs to: a bubble or a question of a program leads to its main window.</summary>
  public static IntPtr Main(IntPtr h) { var o = h == IntPtr.Zero ? h : GetAncestor(h, 3); return o != IntPtr.Zero && IsWindowVisible(o) && Title(o).Length > 0 ? o : h; }
  public static uint Owner(IntPtr h) { GetWindowThreadProcessId(h, out var p); return p; }
  static readonly uint me = (uint)Process.GetCurrentProcess().Id;
  public static bool Ours(IntPtr h) => Owner(h) == me;
  /// <summary>Where the window is on the screen, in real pixels, without its invisible resize border.</summary>
  public static Rectangle Frame(IntPtr h) { if (DwmFrame(h, 9, out var b, 16) == 0 && b.R > b.L) return b.Rect; return GetWindowRect(h, out b) ? b.Rect : Rectangle.Empty; }
  public static Rectangle Outer(IntPtr h) => GetWindowRect(h, out var b) ? b.Rect : Rectangle.Empty;
  static bool Cloaked(IntPtr h) => DwmGetWindowAttribute(h, 14, out var v, 4) == 0 && v != 0;
  /// <summary>Visible windows, the one in front first.</summary>
  public static List<IntPtr> All() { var l = new List<IntPtr>(); EnumWindows((h, _) => { if (IsWindowVisible(h) && !Cloaked(h)) l.Add(h); return true; }, IntPtr.Zero); return l; }
  static readonly string[] shell = ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"];
  /// <summary>A window a person would call a window: it has a title, a size, and it is not ours or the taskbar.</summary>
  public static bool Real(IntPtr h) { if (Ours(h) || Title(h).Length == 0 || Array.IndexOf(shell, Class(h)) >= 0 || (GetLong(h, -20) & 0x80) != 0) return false; if (IsIconic(h)) return true; var f = Frame(h); return f.Width > 60 && f.Height > 40; }
  public static List<IntPtr> Open() => All().FindAll(Real);
  /// <summary>The window in front of the user, looking past our own.</summary>
  public static IntPtr Front() { var h = GetForegroundWindow(); if (h != IntPtr.Zero && !Ours(h)) return h; foreach (var w in Open()) if (!IsIconic(w)) return w; return IntPtr.Zero; }
  /// <summary>Menus and lists that opened over the front window.</summary>
  public static List<IntPtr> Over(IntPtr front) {
    var l = new List<IntPtr>(); var pid = Owner(front);
    foreach (var h in All()) {
      if (h == front) break; if (Ours(h)) continue; var c = Class(h); var f = Frame(h); if (f.Width < 20 || f.Height < 12) continue;
      if (c is "#32768" or "ComboLBox" or "Xaml_WindowedPopupClass" || (Owner(h) == pid && c is not ("tooltips_class32" or "IME" or "MSCTFIME UI"))) l.Add(h);
    }
    return l;
  }
  static readonly string[] flyouts = { "SearchHost", "SearchApp", "SearchUI", "StartMenuExperienceHost" };
  public static bool Raise(IntPtr h) {
    if (IsIconic(h)) ShowWindow(h, 9);
    for (var i = 0; i < 6 && GetForegroundWindow() != h; i++) {
      if (i > 0) Nudge();                                                    // Windows lets the program with the last input change the front window
      if (i is 2 or 4 && Exe(Owner(GetForegroundWindow())) is { Length: > 0 } e && Array.IndexOf(flyouts, Path.GetFileNameWithoutExtension(e)) >= 0) { Send(K(0x1B, 1, 0), K(0x1B, 1, 2)); System.Threading.Thread.Sleep(150); } // the search and Start stay over everything until they are closed
      if (i % 3 < 2) SetForegroundWindow(h);
      else { var to = GetWindowThreadProcessId(GetForegroundWindow(), out _); var my = GetCurrentThreadId(); AttachThreadInput(my, to, true); BringWindowToTop(h); SetForegroundWindow(h); AttachThreadInput(my, to, false); }
      System.Threading.Thread.Sleep(40);
    }
    return GetForegroundWindow() == h;
  }

  // ---- our own windows
  const int Style = -20, NoActivate = 0x08000000, Tool = 0x80, Through = 0x20;
  public static void Dress(IntPtr h, bool active) { var s = GetLong(h, Style) | Tool; SetLong(h, Style, active ? s & ~NoActivate : s | NoActivate); }
  /// <summary>Clicks go through our windows while Claudi uses the mouse.</summary>
  public static void Pass(IntPtr h, bool on) { var s = GetLong(h, Style); SetLong(h, Style, on ? s | Through : s & ~Through); }
  public static void Put(IntPtr h, int x, int y) => SetWindowPos(h, new IntPtr(-1), x, y, 0, 0, 0x0001 | 0x0010);
  /// <summary>Our windows stay out of screenshots, so Claude sees what is under them.</summary>
  public static bool Hidden(IntPtr h, bool on) => SetWindowDisplayAffinity(h, on ? 0x11u : 0u);
  /// <summary>Claudi's own windows.</summary>
  public static IntPtr[] Mine = [];
  /// <summary>Takes them out of Claudi's own pictures only: when the user shares or records the screen, they stay in it.</summary>
  public static T Without<T>(Func<T> f) {
    var here = Array.FindAll(Mine, IsWindowVisible); if (here.Length == 0) return f(); var soft = Array.TrueForAll(here, h => Hidden(h, true)); if (!soft) foreach (var h in here) ShowWindow(h, 0);
    try { DwmFlush(); DwmFlush(); return f(); } finally { foreach (var h in here) if (soft) Hidden(h, false); else ShowWindow(h, 8); }
  }
  [DllImport("dwmapi")] static extern int DwmFlush();

  // ---- who
  static T With<T>(uint pid, T or, Func<IntPtr, T> f) { var p = OpenProcess(0x1000, false, pid); if (p == IntPtr.Zero) return or; try { return f(p); } finally { CloseHandle(p); } }
  public static string Exe(uint pid) => With(pid, "", p => { var b = new StringBuilder(1024); var n = 1024; return QueryFullProcessImageName(p, 0, b, ref n) ? b.ToString() : ""; });
  static readonly Dictionary<string, string> names = new(StringComparer.OrdinalIgnoreCase);
  public static string App(IntPtr h) {
    var e = Exe(Owner(h)); if (e.Length == 0) return "";
    lock (names) { if (names.TryGetValue(e, out var n)) return n; try { n = FileVersionInfo.GetVersionInfo(e).FileDescription?.Trim() ?? ""; } catch (FileNotFoundException) { n = ""; } if (n.Length == 0) n = Path.GetFileNameWithoutExtension(e); return names[e] = n; }
  }
  /// <summary>1 raised, 0 not, -1 Windows would not say, which happens only for a program with more rights than ours.</summary>
  static int Raised(uint pid) => With(pid, -1, p => { if (!OpenProcessToken(p, 8, out var t)) return -1; try { return GetTokenInformation(t, 20, out var v, 4, out _) ? v != 0 ? 1 : 0 : -1; } finally { CloseHandle(t); } });
  static readonly bool high = Raised(me) == 1;
  /// <summary>What stops the hands right now, for Claude, or null.</summary>
  public static string? Blocked(IntPtr h) {
    var d = OpenInputDesktop(0, false, 1);
    if (d == IntPtr.Zero) return "the computer shows its lock screen or a Windows approval question, and only the user can press there. Tell them.";
    CloseDesktop(d);
    return !high && h != IntPtr.Zero && Raised(Owner(h)) != 0 && Array.IndexOf(shell, Class(h)) < 0 ? "the window in front runs as administrator, and Windows lets no ordinary program click or type in it. The user has to do this step there, or open that program without administrator rights. Tell them." : null;
  }

  // ---- mouse and keyboard
  public static Point Cursor { get { GetCursorPos(out var p); return new(p.X, p.Y); } }
  static void Send(params Input[] a) { if (a.Length > 0 && SendInput((uint)a.Length, a, Marshal.SizeOf(typeof(Input))) != a.Length) throw new Win32Exception(); }
  static Input M(uint flags, int x = 0, int y = 0, uint data = 0) => new() { type = 0, u = new() { m = new() { x = x, y = y, data = data, flags = flags } } };
  static Input K(ushort vk, ushort scan, uint flags) => new() { type = 1, u = new() { k = new() { vk = vk, scan = scan, flags = flags } } };
  static void Nudge() => Send(M(0x0001));
  [StructLayout(LayoutKind.Sequential)] struct Gui { public int size, flags; public IntPtr active, focus, capture, menu, move, caret; public int l, t, r, b; }
  [DllImport("user32")] static extern bool GetGUIThreadInfo(uint thread, ref Gui g);
  [DllImport("kernel32")] static extern IntPtr GetCurrentProcess();
  [DllImport("kernel32")] static extern bool TerminateProcess(IntPtr p, uint code);
  public static void End(int code) => TerminateProcess(GetCurrentProcess(), (uint)code);
  /// <summary>The kind of the control that gets the keys now, by its name in Windows.</summary>
  public static string Focused() { var g = new Gui { size = Marshal.SizeOf(typeof(Gui)) }; if (!GetGUIThreadInfo(0, ref g) || g.focus == IntPtr.Zero) return ""; var s = new StringBuilder(128); GetClassName(g.focus, s, 128); return s.ToString(); }
  /// <summary>Whether the keys go to a text control of the new kind, the one of the Notepad in Windows 11. A window that has just opened may not say yet where its keyboard is, so the controls in it count too.</summary>
  public static bool Slow() {
    const string kind = "RichEditD2D"; if (Focused().StartsWith(kind, StringComparison.Ordinal)) return true;
    var found = false; EnumChildWindows(Foreground, (h, _) => !(found = Class(h).StartsWith(kind, StringComparison.Ordinal)), IntPtr.Zero); return found;
  }
  [DllImport("user32")] static extern bool EnumChildWindows(IntPtr of, Each f, IntPtr p);
  public static void MoveTo(int x, int y) {
    int l = GetSystemMetrics(76), t = GetSystemMetrics(77), w = GetSystemMetrics(78), h = GetSystemMetrics(79);
    Send(M(0x0001 | 0x8000 | 0x4000, (int)Math.Ceiling((x - l) * 65536.0 / w), (int)Math.Ceiling((y - t) * 65536.0 / h)));
    if (GetCursorPos(out var p) && (Math.Abs(p.X - x) > 1 || Math.Abs(p.Y - y) > 1)) SetCursorPos(x, y);
  }
  public static void Press(bool right, bool down) => Send(M(right ? down ? 0x0008u : 0x0010u : down ? 0x0002u : 0x0004u));
  public static void Wheel(int by, bool across) => Send(M(across ? 0x1000u : 0x0800u, 0, 0, unchecked((uint)by)));
  static readonly HashSet<int> extended = [0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2D, 0x2E, 0x5B, 0x5C, 0x5D, 0x90, 0xA3, 0xA5, 0xAD, 0xAE, 0xAF, 0xB0, 0xB1, 0xB2, 0xB3];
  static Input Key(int vk, bool up) => K((ushort)vk, (ushort)MapVirtualKey((uint)vk, 0), (extended.Contains(vk) ? 1u : 0u) | (up ? 2u : 0u));
  public static void Chord(IReadOnlyList<int> keys) {
    var a = new List<Input>(); foreach (var k in keys) a.Add(Key(k, false)); for (var i = keys.Count - 1; i >= 0; i--) a.Add(Key(keys[i], true)); Send([.. a]);
  }
  public static void Letters(string s) { var a = new List<Input>(); foreach (var c in s) { a.Add(K(0, c, 4)); a.Add(K(0, c, 4 | 2)); } Send([.. a]); }
}
