// How long a machine takes to start a command, one difference at a time. Tests.exe --shell
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

namespace Claudi;

static partial class Tests {
  static void Starts() {
    Console.WriteLine($"process {RuntimeInformation.ProcessArchitecture}, machine {RuntimeInformation.OSArchitecture}, {Environment.ProcessorCount} processors");
    var shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"); var home = Path.GetTempPath();
    void Plain(string what, string file, string args, bool window, bool input) {
      var t = Stopwatch.StartNew(); using var p = new Process { StartInfo = new ProcessStartInfo(file, args) { UseShellExecute = false, CreateNoWindow = !window, RedirectStandardOutput = true, RedirectStandardInput = input, WorkingDirectory = home } };
      p.Start(); var text = p.StandardOutput.ReadToEndAsync(); if (input) p.StandardInput.Close(); var done = p.WaitForExit(25000); Console.WriteLine($"{what}: {(done ? "ended" : "STILL RUNNING")} {t.ElapsedMilliseconds} ms, says {(text.Wait(500) ? text.Result.Trim() : "nothing yet")}"); if (!done) p.Kill();
    }
    Plain("cmd", "cmd.exe", "/c echo 1", false, false); Plain("powershell", shell, "-NoLogo -NoProfile -NonInteractive -Command 1", false, false);
    // Where does it stay? Every step writes how long after the start it was reached.
    const string steps = "$t=[Diagnostics.Process]::GetCurrentProcess().StartTime; function S($n) { [Console]::Error.WriteLine($n + ' ' + [int]([DateTime]::Now-$t).TotalMilliseconds) }; S 'begin'; [Console]::Error.WriteLine($env:PSModulePath); $e=[Text.UTF8Encoding]::new($false); S 'type'; [Console]::OutputEncoding=$e; S 'encoding'; $e=New-Object Text.UTF8Encoding $false; S 'New-Object'; Remove-Item Env:CLAUDI_RUN; S 'Remove-Item'; 1 | Out-String -Stream -Width 220; S 'Out-String'; Get-Item C:\\Windows | Out-Null; S 'Get-Item'";
    void Steps(string what, Dictionary<string, string> env) {
      var t = Stopwatch.StartNew(); var end = new ManualResetEvent(false); var said = ""; var c = new Child(shell, ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", steps], home, true, env);
      c.Out += s => said += s; c.Err += s => said += s; c.Ended += _ => end.Set(); c.Start(false); c.CloseInput();
      Console.WriteLine($"{what}: {(end.WaitOne(30000) ? "ended" : c.Running ? "STILL RUNNING" : "GONE BUT NOT TOLD")} {t.ElapsedMilliseconds} ms\n  {said.Trim().Replace("\r", "").Replace("\n", "\n  ")}"); c.Kill();
    }
    var own = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\Modules");
    Steps("steps, no module path", new() { ["CLAUDI_RUN"] = "1" }); Steps("steps, again", new() { ["CLAUDI_RUN"] = "1" }); Steps("steps, only the modules of Windows", new() { ["CLAUDI_RUN"] = "1", ["PSModulePath"] = own });
  }
}
