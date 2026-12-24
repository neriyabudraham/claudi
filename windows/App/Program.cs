// Claudi for Windows.
using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows;

namespace Claudi;

static class Program {
  [STAThread] static int Main(string[] args) {
    string? Of(string name) { var i = Array.IndexOf(args, name); return i >= 0 && i + 1 < args.Length ? args[i + 1] : null; }
    var check = Of("--check"); var folder = check != null ? Path.Combine(Path.GetTempPath(), "claudi-check-ניסיון-" + Guid.NewGuid().ToString("n")) : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Claudi"); Directory.CreateDirectory(folder); Log.Path = Path.Combine(folder, "claudi.log");
    // one Claudi for each user: a second start opens the first
    using var one = new Mutex(true, check != null ? @"Local\ClaudiCheck" : @"Local\Claudi", out var first); using var call = new EventWaitHandle(false, EventResetMode.AutoReset, check != null ? @"Local\ClaudiCheckOpen" : @"Local\ClaudiOpen"); if (!first) { call.Set(); return 0; }
    System.Net.ServicePointManager.SecurityProtocol |= System.Net.SecurityProtocolType.Tls12;
    AppDomain.CurrentDomain.UnhandledException += (_, e) => Log.Write("crash: " + e.ExceptionObject);
    var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown, Resources = Look.Styles() }; app.DispatcherUnhandledException += (_, e) => { Log.Write("window: " + e.Exception); e.Handled = check == null; };
    System.Windows.Forms.Application.EnableVisualStyles(); Stage? stage = null; var code = 0;
    app.Startup += async (_, _) => {
      stage = new Stage(folder);
      if (check != null) { code = await new Checks(stage, folder, Of("--shots") ?? folder).Run(check, args.Contains("--brain"), Of("--hear")); app.Shutdown(); return; }
      stage.Start(); if (!args.Contains("--quiet") && stage.Agent.Store.Yes("started")) stage.Open(); stage.Agent.Store.Set("started", true);
      new Thread(() => { while (true) { call.WaitOne(); app.Dispatcher.BeginInvoke(new Action(stage.Open)); } }) { IsBackground = true }.Start();
    };
    app.SessionEnding += (_, _) => app.Shutdown(); app.Run(); stage?.Dispose(); GC.KeepAlive(one); return code;
  }
}
