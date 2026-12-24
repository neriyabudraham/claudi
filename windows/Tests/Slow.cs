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
    void Ours(string what, bool keep, bool close, params string[] args) {
      var t = Stopwatch.StartNew(); var end = new ManualResetEvent(false); var said = ""; var c = new Child(shell, args, home, keep); c.Out += s => said += s; c.Ended += _ => end.Set(); c.Start(false); if (close) c.CloseInput();
      Console.WriteLine($"{what}: {(end.WaitOne(25000) ? "ended" : c.Running ? "STILL RUNNING" : "GONE BUT NOT TOLD")} {t.ElapsedMilliseconds} ms, says {said.Trim()}"); c.Kill();
    }
    Plain("cmd", "cmd.exe", "/c echo 1", false, false); Plain("powershell", shell, "-NoLogo -NoProfile -NonInteractive -Command 1", false, false); Plain("again", shell, "-NoLogo -NoProfile -NonInteractive -Command 1", false, false);
    Plain("with an input", shell, "-NoLogo -NoProfile -NonInteractive -Command 1", false, true); Plain("with a window", shell, "-NoLogo -NoProfile -NonInteractive -Command 1", true, false);
    Plain("bypass", shell, "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command 1", false, false); Plain("utf-8", shell, "-NoLogo -NoProfile -NonInteractive -Command \"[Console]::OutputEncoding=New-Object Text.UTF8Encoding $false; 1\"", false, false);
    Ours("child, input closed", true, true, "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", "1"); Ours("child, input open", true, false, "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", "1"); Ours("child of the job", false, true, "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", "1");
  }
}
