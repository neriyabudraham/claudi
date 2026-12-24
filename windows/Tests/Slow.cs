// Why a command does not come back on a machine, one difference at a time, all side by side. Tests.exe --shell
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;

namespace Claudi;

static partial class Tests {
  static void Starts() {
    Console.WriteLine($"process {RuntimeInformation.ProcessArchitecture}, machine {RuntimeInformation.OSArchitecture}, {Environment.ProcessorCount} processors");
    var system = Environment.SystemDirectory; var shell = Path.Combine(system, @"WindowsPowerShell\v1.0\powershell.exe"); var own = Path.Combine(system, @"WindowsPowerShell\v1.0\Modules");
    var small = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"SysWOW64\WindowsPowerShell\v1.0\powershell.exe");
    const string make = "$e=New-Object Text.UTF8Encoding $false; 'ok'", get = "$e=Get-Item C:\\; 'ok'", bypass = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass", plain = "-NoLogo -NoProfile -NonInteractive";
    async Task One(string what, string file, string args, string script, bool window = false, bool close = true, string? modules = "", bool error = true) {
      var i = new ProcessStartInfo(file, args + " -Command \"" + script + "\"") { UseShellExecute = false, CreateNoWindow = !window, RedirectStandardOutput = true, RedirectStandardError = error, RedirectStandardInput = true, WorkingDirectory = Path.GetTempPath() };
      if (modules != null) { i.Environment.Remove("PSModulePath"); if (modules != "") i.Environment["PSModulePath"] = modules; }
      var t = Stopwatch.StartNew(); using var p = Process.Start(i)!; var o = p.StandardOutput.ReadToEndAsync(); var e = error ? p.StandardError.ReadToEndAsync() : Task.FromResult(""); if (close) p.StandardInput.Close();
      var done = await Task.Run(() => p.WaitForExit(40000)); var ms = t.ElapsedMilliseconds; var more = "";
      if (!done) {
        try { p.Refresh(); more = $" cpu {p.TotalProcessorTime.TotalMilliseconds:0} ms; threads " + string.Join(" ", p.Threads.Cast<ProcessThread>().Select(x => x.ThreadState == System.Diagnostics.ThreadState.Wait ? x.WaitReason.ToString() : x.ThreadState.ToString()).GroupBy(x => x).Select(g => g.Key + "x" + g.Count()))
          + "; last modules " + string.Join(" ", p.Modules.Cast<ProcessModule>().Reverse().Take(14).Select(x => x.ModuleName)); } catch (Exception x) { more += " " + x.Message; }
        try { p.Kill(true); } catch { }
      }
      var said = await Task.WhenAny(o, Task.Delay(1500)) == o ? o.Result.Trim() : "nothing yet"; var bad = e.IsCompleted ? e.Result.Trim() : "";
      Console.WriteLine($"{(done ? "ended" : "HANGS")} {ms,6} ms  {what}: {said}{(bad == "" ? "" : " / " + bad.Substring(0, Math.Min(200, bad.Length)))}{more}");
    }
    One("first, only to warm up", shell, bypass, "1").Wait();
    Task.WaitAll([
      One("as it is", shell, bypass, make), One("module path untouched", shell, bypass, make, modules: null), One("module path of Windows", shell, bypass, make, modules: own),
      One("input left open", shell, bypass, make, close: false), One("with a window", shell, bypass, make, window: true), One("no Bypass", shell, plain, make)]);
    Task.WaitAll([
      One("Get-Item instead", shell, bypass, get), One("the module by its path", shell, bypass, "Import-Module '" + own + "\\Microsoft.PowerShell.Utility\\Microsoft.PowerShell.Utility.psd1'; 'ok'"),
      One("errors not taken", shell, bypass, make, error: false), One("the 32 bit one", small, bypass, make), One("no new object", shell, bypass, "$e=[Text.UTF8Encoding]::new($false); 'ok'"), One("alone, once more", shell, bypass, make)]);
  }
}
