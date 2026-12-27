// Runs: commands. A short one answers at once; a long one goes on by itself, and Claude is told the moment it ends.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed class Runs(string home) {
  sealed class One(int n, string title, Child child) {
    public readonly int N = n; public readonly string Title = title; public readonly Child Child = child; public readonly StringBuilder Text = new();
    public readonly TaskCompletionSource<int> End = new(TaskCreationOptions.RunContinuationsAsynchronously); public bool Alone, Stopped;
    public void Add(string s) { lock (Text) { Text.Append(s); if (Text.Length > 400_000) Text.Remove(20_000, Text.Length - 300_000); } }
    public string Read() { lock (Text) return Clean(Text.ToString()); }
  }
  readonly List<One> all = []; int count;
  public TimeSpan Patience = TimeSpan.FromSeconds(45);
  /// <summary>A command that went on by itself has ended: what to tell Claude.</summary>
  public event Action<string>? Finished;
  public event Action? Changed;
  /// <summary>What to say of a command that went on by itself, where nobody can be told that it ended. {0} = its number.</summary>
  public string? Later;
  public List<string> Going { get { lock (all) return all.Where(x => x.Alone && !x.End.Task.IsCompleted).Select(x => x.Title).ToList(); } }

  // The command travels in the environment: no quoting, no temporary file, any alphabet.
  // The two modules every command needs are loaded by their place: looking for them by name makes PowerShell read every module on the computer first, close to a minute where there are many.
  const string Frame = "$ProgressPreference='SilentlyContinue'; foreach ($m in 'Utility','Management') { Import-Module ($PSHOME + '\\Modules\\Microsoft.PowerShell.' + $m + '\\Microsoft.PowerShell.' + $m + '.psd1') }; Remove-Variable m; [Console]::OutputEncoding=New-Object Text.UTF8Encoding $false; $OutputEncoding=[Console]::OutputEncoding; "
    + "function trash { Add-Type -AssemblyName Microsoft.VisualBasic; foreach ($a in $args) { foreach ($i in @(Get-Item -Path $a -Force -ErrorAction Stop)) { if ($i.PSIsContainer) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($i.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin') } else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($i.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin') }; 'in the Recycle Bin: ' + $i.FullName } } }; "
    + "$global:LASTEXITCODE=$null; $global:ClaudiOk=$true; $run=[scriptblock]::Create($env:CLAUDI_RUN + [char]10 + '$global:ClaudiOk=$?'); Remove-Item Env:CLAUDI_RUN; . $run | Out-String -Stream -Width 220; if ($null -ne $LASTEXITCODE) { exit $LASTEXITCODE }; if (-not $ClaudiOk) { exit 1 }; exit 0";
  Child Make(string command) => Child.Windows
    ? new Child(Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"), ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", Frame], home, true, new() { ["CLAUDI_RUN"] = command })
    : new Child("/bin/sh", ["-c", command], home, true);

  public async Task<string> Run(string command, bool alone, string title, CancellationToken stop, TimeSpan? patience = null) {
    One r;
    lock (all) {
      if (all.Count(x => !x.End.Task.IsCompleted) >= 12) return "ERROR: twelve commands are already running";
      r = new One(++count, title.Trim().Length > 0 ? title.Trim() : "פקודה", Make(command)); all.Add(r); all.RemoveAll(x => x.End.Task.IsCompleted && x.N < count - 30);
    }
    r.Child.Out += r.Add; r.Child.Err += r.Add; r.Child.Ended += c => { r.End.TrySetResult(c); r.Child.Dispose(); };
    try { r.Child.Start(false); } catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { r.End.TrySetResult(-1); return "ERROR: " + e.Message; }
    r.Child.CloseInput();                                                    // nobody is there to answer a question it might ask
    if (!alone) {
      var first = await Task.WhenAny(r.End.Task, Task.Delay(patience ?? Patience, stop)).ConfigureAwait(false);
      if (first == r.End.Task) return Tell(r, 14_000);
      if (stop.IsCancellationRequested) { r.Stopped = true; r.Child.Kill(); return "stopped by the user"; }
    }
    r.Alone = true; _ = r.End.Task.ContinueWith(_ => { Changed?.Invoke(); if (!r.Stopped) Finished?.Invoke($"[The background command {r.N} «{r.Title}» has ended. {Tell(r, 5000)}\nGo on from here: finish what it was for, and tell the user what came of it.]"); }, TaskScheduler.Default);
    Changed?.Invoke();
    return $"running in the background as run {r.N}. " + (Later != null ? string.Format(Later, r.N) : patience == null ? "You will be told when it ends: do not wait for it and do not ask about it." : "The user's agent is told when it ends, not you: say in your answer that it is still running.") + (r.Read() is { Length: > 0 } s ? "\nSo far:\n" + Fit(s, 2000) : "");
  }
  public string About(int n, bool end) {
    One? r; lock (all) r = all.FirstOrDefault(x => x.N == n); if (r == null) return $"ERROR: there is no run {n}";
    if (end && !r.End.Task.IsCompleted) { r.Stopped = true; r.Child.Kill(); return $"run {n} was ended"; }
    return r.End.Task.IsCompleted ? Tell(r, 8000) : "still running. So far:\n" + Fit(r.Read(), 8000);
  }
  public void EndAll() { List<One> l; lock (all) l = all.Where(x => !x.End.Task.IsCompleted).ToList(); foreach (var r in l) { r.Stopped = true; r.Child.Kill(); } }

  static string Tell(One r, int most) {
    var s = r.Read(); var c = r.End.Task.Result; var why = Child.Windows && Regex.IsMatch(s, "Access (to the path .{0,200} )?is denied|requires elevation|UnauthorizedAccess", RegexOptions.IgnoreCase)
      ? "\n(Windows refused: this needs an administrator, and Claudi does not run as one. Say what the user has to do, or find a way that does not need it.)" : "";
    return (c == 0 ? "" : $"exit code {c}\n") + (s.Length == 0 ? "done, with no output" : Fit(s, most)) + why;
  }
  static string Clean(string s) => Regex.Replace(Regex.Replace(s.Replace("\r\n", "\n"), @"\x1B\[[0-9;?]*[A-Za-z]", ""), @"[ \t]+(?=\n|$)|^#< CLIXML\n(<Objs[^\n]*</Objs>)?", "", RegexOptions.Multiline).Trim('\n', '\r');
  static string Fit(string s, int most) => s.Length <= most ? s : s.Substring(0, most / 4) + $"\n… {s.Length - most} characters left out …\n" + s.Substring(s.Length - most * 3 / 4);
}
