// Where Claudi lives on the computer: a folder of the user, with no administrator and no installer program. The file that was downloaded puts itself there on its first start.
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace Claudi;

static class Home {
  const string Listed = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Claudi", Auto = @"Software\Microsoft\Windows\CurrentVersion\Run";
#if TRIAL
  const int Trust = 20;
#else
  const int Trust = 60;
#endif
  static string Of(Environment.SpecialFolder f) => Environment.GetFolderPath(f);
  /// The path this process was started from: it stays the same also after the file is renamed.
  public static readonly string Me = Process.GetCurrentProcess().MainModule!.FileName;
  public static readonly string Exe = Path.Combine(Of(Environment.SpecialFolder.LocalApplicationData), "Programs", "Claudi", "Claudi.exe"), Data = Path.Combine(Of(Environment.SpecialFolder.LocalApplicationData), "Claudi");
  static readonly string Shortcut = Path.Combine(Of(Environment.SpecialFolder.Programs), "קלודי (Claudi).lnk");
  public static bool Here => string.Equals(Path.GetFullPath(Me), Exe, StringComparison.OrdinalIgnoreCase);
  /// A copy that was built from the source stays as it is.
  public static bool Renews => About.Build > 0 && Here;
  public static int BuildOf(string exe) => File.Exists(exe) ? FileVersionInfo.GetVersionInfo(exe).FilePrivatePart : -1;
  public static Process? Open(string exe, string args = "") => Process.Start(new ProcessStartInfo(exe, args) { UseShellExecute = false, WorkingDirectory = Of(Environment.SpecialFolder.UserProfile) });

  // ---- one at a time
  public static bool Mine(Mutex one, int seconds) { try { return one.WaitOne(seconds * 1000); } catch (AbandonedMutexException) { return true; } }
  public static EventWaitHandle Call(string name) => new(false, EventResetMode.AutoReset, @"Local\" + name);
  /// The copy that runs now closes, as with "יציאה".
  static bool Alone(Mutex one) { if (Mine(one, 0)) return true; using var quit = Call("ClaudiQuit"); quit.Set(); return Mine(one, 20); }

  // ---- arriving
  /// <summary>true when the installed copy took over and this one, from the downloads folder, has nothing more to do.</summary>
  public static bool Settle() {
    try {
      if (BuildOf(Exe) >= About.Build) { Open(Exe)?.Dispose(); return true; }
      using var one = new Mutex(false, @"Local\Claudi"); if (!Alone(one)) { Log.Write("home: the older one does not close"); return false; }
      try {
        // Written, not copied: the note "came from the internet" is about the file that was downloaded, and Windows already asked about it.
        Directory.CreateDirectory(Path.GetDirectoryName(Exe)!); File.WriteAllBytes(Swap.New(Exe), File.ReadAllBytes(Me)); Swap.In(Exe); Register(); Link(Shortcut, Exe);
      } finally { one.ReleaseMutex(); }
      Log.Write("home: installed build " + About.Build); Open(Exe)?.Dispose(); return true;
    } catch (Exception e) { Log.Write("home: " + e); return false; } // it still works from where it is
  }
  /// What "Installed apps" of Windows shows. After an update it must tell the new version.
  public static void Register() {
    try {
      using var k = Registry.CurrentUser.CreateSubKey(Listed); if (k.GetValue("DisplayVersion") as string == About.Version + "." + About.Build) return;
      foreach (var (name, value) in new (string, object)[] {
        ("DisplayName", "קלודי (Claudi)"), ("DisplayVersion", About.Version + "." + About.Build), ("Publisher", "Botomat"), ("DisplayIcon", Exe), ("InstallLocation", Path.GetDirectoryName(Exe)!), ("URLInfoAbout", "https://claudi.botomat.co.il"),
        ("UninstallString", "\"" + Exe + "\" --uninstall"), ("QuietUninstallString", "\"" + Exe + "\" --uninstall --quiet"), ("NoModify", 1), ("NoRepair", 1), ("EstimatedSize", (int)(new FileInfo(Exe).Length / 1024)) }) k.SetValue(name, value);
    } catch (Exception e) when (e is UnauthorizedAccessException or IOException or System.Security.SecurityException) { Log.Write("home: " + e.Message); }
  }

  // ---- a new version
  /// <summary>The program is already closed, only this thread is left. The new one gets the place and has to say that it is up; when it does not, the old one comes back.</summary>
  public static void Renew(News n, Store store) {
    var name = "ClaudiFresh-" + Guid.NewGuid().ToString("n"); using var up = Call(name); Process? p = null;
    try {
      Swap.In(Exe); p = Open(Exe, "--fresh " + name); var t = Stopwatch.StartNew(); var good = false;
      while (!good && p != null && t.Elapsed.TotalSeconds < Trust) { good = up.WaitOne(200); if (!good && p.HasExited) break; }
      if (good) { Log.Write("update: build " + n.Build + " is up"); return; }
      Log.Write("update: build " + n.Build + (p is { HasExited: true } ? " closed by itself, code " + p.ExitCode : " did not come up")); if (p is { HasExited: false }) { p.Kill(); p.WaitForExit(10_000); }
      Swap.Back(Exe);
    } catch (Exception e) { Log.Write("update: " + e); }
    finally { p?.Dispose(); }
    // Not again by itself: the next version may be better.
    store.Set("bad", n.Build); if (File.Exists(Exe)) Open(Exe, "--back")?.Dispose();
  }
  /// The new one is up when its windows stood for a few seconds.
  public static void Up(string name) { if (!name.StartsWith("ClaudiFresh-", StringComparison.Ordinal)) return; using var up = Call(name); up.Set(); }

  // ---- leaving
  /// <summary>The way out is as short as the way in. Claude Code is a program of its own and stays.</summary>
  public static int Remove(bool quiet) {
    var all = false; if (!quiet) { _ = new Application { Resources = Look.Styles(), ShutdownMode = ShutdownMode.OnExplicitShutdown }; var w = new Farewell(); w.ShowDialog(); if (!w.Yes) return 0; all = w.All; }
    using var one = new Mutex(false, @"Local\Claudi"); if (!Alone(one)) return 1;
    using (var k = Registry.CurrentUser.OpenSubKey(Auto, true)) k?.DeleteValue("Claudi", false); Registry.CurrentUser.DeleteSubKeyTree(Listed, false); Claudi.OwnLink.Unregister();
    var it = new ClaudeApp(new Store(Data)); if (it.Joined) it.Set(false); foreach (var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(Exe))) using (p) try { if (p.Id != Process.GetCurrentProcess().Id && Win.Exe((uint)p.Id).StartsWith(Path.GetDirectoryName(Exe)!, StringComparison.OrdinalIgnoreCase)) { p.Kill(); p.WaitForExit(3000); } } catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { } // those that the Claude app started
    Gone(() => File.Delete(Shortcut)); Gone(() => Directory.Delete(all ? Data : Path.Combine(Data, "hearing"), true)); Swap.Tidy(Exe);
    if (Here) {
      // A program cannot delete itself while it runs: it steps aside, and a moment later it is deleted, with the letters that its window still holds.
      var aside = "claudi-gone-" + Guid.NewGuid().ToString("n") + ".exe"; Gone(() => File.Move(Exe, Path.Combine(Path.GetTempPath(), aside)));
      Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "cmd.exe"), "/d /c ping -n 4 127.0.0.1 >nul & del /q \"" + aside + "\"" + (all ? " & rd /s /q \"%LOCALAPPDATA%\\Claudi\"" : "")) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Path.GetTempPath() })?.Dispose();
    } else Gone(() => File.Delete(Exe));
    Gone(() => Directory.Delete(Path.GetDirectoryName(Exe)!)); one.ReleaseMutex(); return 0;
  }
  static void Gone(Action a) { try { a(); } catch (DirectoryNotFoundException) { } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("leaving: " + e.Message); } }

  // ---- the Start menu
  static void Link(string at, string to) {
    var l = (IShellLinkW)new ShellLink(); l.SetPath(to); l.SetWorkingDirectory(Path.GetDirectoryName(to)!); l.SetDescription("קלודי"); l.SetIconLocation(to, 0); ((IPersistFile)l).Save(at, true); Marshal.FinalReleaseComObject(l);
  }
  [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class ShellLink { }
  [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("000214F9-0000-0000-C000-000000000046")]
  interface IShellLinkW {
    void GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder s, int n, IntPtr data, uint flags); void GetIDList(out IntPtr id); void SetIDList(IntPtr id);
    void GetDescription([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder s, int n); void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string s);
    void GetWorkingDirectory([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder s, int n); void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string s);
    void GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder s, int n); void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string s);
    void GetHotkey(out short key); void SetHotkey(short key); void GetShowCmd(out int how); void SetShowCmd(int how);
    void GetIconLocation([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder s, int n, out int i); void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string s, int i);
    void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string s, uint reserved); void Resolve(IntPtr window, uint flags); void SetPath([MarshalAs(UnmanagedType.LPWStr)] string s);
  }
}

/// <summary>One question before leaving: what happens to what Claudi remembers.</summary>
sealed class Farewell : Window {
  public bool Yes; public bool All => box.IsChecked == true; readonly CheckBox box;
  public Farewell() {
    Title = "הסרת קלודי"; SourceInitialized += (_, _) => Win.Dark(new System.Windows.Interop.WindowInteropHelper(this).Handle); FlowDirection = FlowDirection.RightToLeft; ResizeMode = ResizeMode.NoResize; SizeToContent = SizeToContent.Height; Width = 440; WindowStartupLocation = WindowStartupLocation.CenterScreen; Background = Look.Floor; FontFamily = Look.Font(Home.Data); FontSize = 16;
    TextBlock Line(string s, double size, System.Windows.Media.Brush b, double under) => new() { Text = s, FontSize = size, Foreground = b, TextWrapping = TextWrapping.Wrap, Margin = new(0, 0, 0, under) };
    box = new() { Content = Line("למחוק גם את הזיכרון וההגדרות", 16, Look.Ink, 0), Foreground = Look.Ink, VerticalContentAlignment = VerticalAlignment.Center, Margin = new(0, 0, 0, 22) };
    var go = Look.Button("להסיר", true, () => { Yes = true; Close(); }); var no = Look.Button("להשאיר", false, Close); no.IsCancel = true; go.Margin = new(0, 0, 10, 0);
    var row = new StackPanel { Orientation = Orientation.Horizontal }; row.Children.Add(go); row.Children.Add(no);
    var all = new StackPanel { Margin = new(26, 22, 26, 24) }; foreach (var x in new UIElement[] { Line("להסיר את קלודי מהמחשב?", 21, Look.Ink, 6), Line("Claude Code הוא תוכנה נפרדת, והוא נשאר.", 15, Look.Dim, 18), box, row }) all.Children.Add(x); Content = all;
  }
}
