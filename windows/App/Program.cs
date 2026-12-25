// Claudi for Windows.
using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;

namespace Claudi;

static class Program {
  [STAThread] static int Main(string[] args) {
#if BROKEN
    if (args.Contains("--fresh")) return 3; // in the rehearsal: a new version that closes at once
#elif HANGS
    if (args.Contains("--fresh")) Thread.Sleep(Timeout.Infinite); // in the rehearsal: a new version that never comes up
#endif
    string? link = null; if (args.Length > 0 && args[0] == "--link") { link = args.Length == 2 ? args[1] : null; args = []; } // from a page in the browser: nothing in it is an order
    string? Of(string name) { var i = Array.IndexOf(args, name); return i >= 0 && i + 1 < args.Length ? args[i + 1] : null; }
    var check = Of("--check"); var folder = check != null ? Path.Combine(Path.GetTempPath(), "claudi-check-ניסיון-" + Guid.NewGuid().ToString("n")) : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Claudi"); Directory.CreateDirectory(folder); Log.Path = Path.Combine(folder, "claudi.log");
    // one Claudi for each user: a second start opens the first
    Log.Path = Path.Combine(folder, "claudi.log"); if (args.Contains("--uninstall")) { var gone = Home.Remove(args.Contains("--quiet")); Win.End(gone); return gone; }
    if (check == null && About.Build > 0 && !Home.Here && Home.Settle()) return 0;
    var fresh = Of("--fresh"); var back = args.Contains("--back"); var tail = check != null ? "Check" : "";
    using var one = new Mutex(false, @"Local\Claudi" + tail); using var call = Home.Call("Claudi" + tail + "Open"); using var quit = Home.Call("Claudi" + tail + "Quit"); if (!Home.Mine(one, fresh != null || back ? 30 : 0)) { OwnLink.Hand(folder, link); call.Set(); return 0; }
    OwnLink.Take(folder);
    System.Net.ServicePointManager.SecurityProtocol |= System.Net.SecurityProtocolType.Tls12;
    AppDomain.CurrentDomain.UnhandledException += (_, e) => Log.Write("crash: " + e.ExceptionObject);
    var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown, Resources = Look.Styles() }; app.DispatcherUnhandledException += (_, e) => { Log.Write("window: " + e.Exception); e.Handled = check == null; };
    System.Windows.Forms.Application.EnableVisualStyles(); Stage? stage = null; var code = 0; using var over = new ManualResetEvent(false);
    app.Startup += async (_, _) => {
      var cloud = check != null ? new Cloud() : null; stage = new Stage(folder, cloud);
      if (check != null) { code = await new Checks(stage, folder, Of("--shots") ?? folder, cloud!).Run(check, args.Contains("--brain"), Of("--hear")); app.Shutdown(); return; }
      stage.Start(); if (fresh == null && !back && !args.Contains("--quiet") && stage.Agent.Store.Yes("started")) stage.Open(); stage.Agent.Store.Set("started", true);
      new Thread(() => { while (true) { var n = WaitHandle.WaitAny([call, quit, over]); if (n == 2) return; app.Dispatcher.BeginInvoke(n == 1 ? new Action(app.Shutdown) : OwnLink.Take(folder) is { } back ? () => stage.Linked(back) : stage.Open); if (n == 1) { Guard(8); return; } } }) { IsBackground = true }.Start();
      if (back) stage.Arrived(true); else if (fresh != null) { await Task.Delay(5000); Home.Up(fresh); stage.Arrived(false); }
    };
    app.SessionEnding += (_, _) => app.Shutdown(); app.Run(); over.Set(); Guard(12); stage?.Dispose(); closed = true; one.ReleaseMutex(); Log.Write("closed");
    if (stage?.Next is { } next) Home.Renew(next, stage.Agent.Store); Win.End(code); return code;
  }
  // Everything is saved and let go by now. What is left is Windows taking the program apart, and that may take many seconds, or stop on a driver of a microphone.
  static volatile bool closed;
  static void Guard(int seconds) => new Thread(() => { Thread.Sleep(seconds * 1000); if (closed) return; Log.Write("closing took too long"); Win.End(1); }) { IsBackground = true }.Start();
}
