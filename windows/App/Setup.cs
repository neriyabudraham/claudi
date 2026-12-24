// Setup: puts Claude Code on the computer and opens its sign-in, both with Anthropic's own commands.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public static class Setup {
  static async Task<(int Code, string Text)> Run(string file, IEnumerable<string> args, int seconds, CancellationToken stop = default) {
    var t = new StringBuilder(); var end = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously); using var c = new Child(file, args, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), false);
    void Add(string s) { lock (t) if (t.Length < 20_000) t.Append(s).Append('\n'); } c.Out += Add; c.Err += Add; c.Ended += n => end.TrySetResult(n);
    try { c.Start(true); c.CloseInput(); } catch (System.ComponentModel.Win32Exception e) { return (-1, e.Message); }
    if (await Task.WhenAny(end.Task, Task.Delay(seconds * 1000, stop)) != end.Task) { c.Kill(); return stop.IsCancellationRequested ? (-3, "stopped") : (-2, "timeout"); } lock (t) return (end.Task.Result, t.ToString());
  }
  static string Shell => Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
  /// <summary>null when it worked, else a sentence for the user.</summary>
  public static async Task<string?> Install(CancellationToken stop = default) {
    var (code, text) = await Run(Shell, ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", "[Net.ServicePointManager]::SecurityProtocol = 'Tls12'; $ProgressPreference = 'SilentlyContinue'; irm https://claude.ai/install.ps1 | iex"], 900, stop);
    if (Brain.Installed() != null) return null; Log.Write("install: " + code + " " + Eyes.Clean(text, 300)); return code == -3 ? "ההתקנה הופסקה. אפשר להתחיל אותה שוב." : code == -2 ? "ההתקנה של Claude Code ארכה יותר מדי. אפשר לנסות שוב." : "ההתקנה של Claude Code לא הצליחה. כדאי לבדוק את החיבור לאינטרנט ולנסות שוב.";
  }
  /// <summary>Whether Claude Code has an account now.</summary>
  public static async Task<bool> In() { if (Brain.Installed() is not { } c) return false; var (code, text) = await Run(c.File, [.. c.Before, "auth", "status"], 30); return code == 0 && text.IndexOf("\"loggedIn\": false", StringComparison.Ordinal) < 0; }
  /// <summary>Opens the sign-in page in the browser, and waits until it is done.</summary>
  public static async Task<string?> Login(CancellationToken stop = default) {
    if (Brain.Installed() is not { } c) return "Claude Code עוד לא מותקן במחשב."; var (code, text) = await Run(c.File, [.. c.Before, "auth", "login"], 600, stop); if (code == 0 && await In()) return null;
    Log.Write("login: " + code); return code is -2 or -3 ? "הכניסה לא הושלמה. אפשר לנסות שוב." : "הכניסה לחשבון לא הצליחה. אפשר לנסות שוב.";
  }
  /// <summary>Adds the Hebrew voice of Windows. Windows itself asks for the permission of whoever manages the computer.</summary>
  public static async Task<string?> Voice(CancellationToken stop = default) {
    const string failed = "Windows לא הצליח להוסיף את הקול. אפשר לנסות שוב, או להוסיף אותו בהגדרות של Windows, תחת דיבור.";
    try {
      using var p = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Shell, "-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -Command \"Add-WindowsCapability -Online -Name 'Language.TextToSpeech~~~he-IL~0.0.1.0'\"") { UseShellExecute = true, Verb = "runas", WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden });
      var t = System.Diagnostics.Stopwatch.StartNew(); while (p is { HasExited: false }) { if (stop.IsCancellationRequested) return "הפסקתי לחכות. אם Windows יסיים להוסיף את הקול, אפשר יהיה להדליק אותו מהתפריט."; if (t.Elapsed.TotalMinutes > 10) return failed; await Task.Delay(400); }
      for (var i = 0; i < 5; i++) { if (await Task.Run(() => Mouth.Has())) return null; await Task.Delay(1000); } Log.Write("voice: ended with " + p?.ExitCode); return failed;
    } catch (System.ComponentModel.Win32Exception e) { Log.Write("voice: " + e.Message); return "בלי האישור של Windows אי אפשר להוסיף את הקול. אני ממשיך בכתב."; }
  }
}
