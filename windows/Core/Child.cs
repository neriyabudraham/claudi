// Child: a program Claudi starts. No window, UTF-8 both ways, and its whole family can be ended with it.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace Claudi;

public sealed class Child : IDisposable {
  public static readonly bool Windows = Path.DirectorySeparatorChar == '\\';
  readonly Process p = new(); readonly IntPtr job; readonly object pen = new();
  int left = 3; int told;                                                  // both outputs and the exit itself: only then has it ended
  public event Action<string>? Out, Err;
  /// <summary>Once, after everything it wrote has been read.</summary>
  public event Action<int>? Ended;

  /// <param name="keep">true: what it opened goes on living after it. false: everything ends with it, and with Claudi.</param>
  public Child(string file, IEnumerable<string> args, string folder, bool keep, Dictionary<string, string>? env = null) {
    var batch = Windows && Path.GetExtension(file).ToLowerInvariant() is ".cmd" or ".bat";
    p.StartInfo = new ProcessStartInfo(batch ? Path.Combine(Environment.SystemDirectory, "cmd.exe") : file, batch ? Batch(file, args) : Line(args)) {
      UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
      StandardOutputEncoding = new UTF8Encoding(false), StandardErrorEncoding = new UTF8Encoding(false), WorkingDirectory = folder,
    };
    if (Windows) p.StartInfo.EnvironmentVariables.Remove("PSModulePath");                              // PowerShell 7 leaves its own here, and Windows PowerShell then misses half of its commands
    foreach (var e in env ?? []) p.StartInfo.EnvironmentVariables[e.Key] = e.Value;
    p.EnableRaisingEvents = true;
    if (Windows) job = Job.Make(!keep);
  }
  public int Id => p.Id;
  public bool Running { get { try { return !p.HasExited; } catch (InvalidOperationException) { return false; } } }

  /// <param name="lines">true: whole lines. false: whatever has come.</param>
  public void Start(bool lines) {
    p.Exited += (_, _) => One();
    p.Start(); if (job != IntPtr.Zero) Job.Add(job, p.Handle);
    Read(p.StandardOutput, lines, s => Out?.Invoke(s)); Read(p.StandardError, lines, s => Err?.Invoke(s));
  }
  void Read(StreamReader r, bool lines, Action<string> f) => new Thread(() => {
    try {
      if (lines) while (r.ReadLine() is { } l) f(l);
      else { var b = new char[4096]; int n; while ((n = r.Read(b, 0, b.Length)) > 0) f(new string(b, 0, n)); }
    } catch (Exception e) when (e is IOException or ObjectDisposedException) { }
    One();
  }) { IsBackground = true }.Start();
  void One() {
    if (Interlocked.Decrement(ref left) > 0) { if (!Running) new Timer(_ => Close(), null, 1500, Timeout.Infinite); return; }        // a program it left open may hold the outputs for ever
    Close();
  }
  void Close() { if (Interlocked.Exchange(ref told, 1) == 0) Ended?.Invoke(p.ExitCode); }

  public bool Send(string line) {
    var b = new UTF8Encoding(false).GetBytes(line + "\n");
    lock (pen) try { var s = p.StandardInput.BaseStream; s.Write(b, 0, b.Length); s.Flush(); return true; } catch (Exception e) when (e is IOException or ObjectDisposedException or InvalidOperationException) { return false; }
  }
  public void CloseInput() { lock (pen) try { p.StandardInput.Close(); } catch (Exception e) when (e is IOException or InvalidOperationException) { } }
  public void Kill() {
    if (job != IntPtr.Zero) Job.End(job);
    try { if (!p.HasExited) p.Kill(); } catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { }
  }
  public void Dispose() { if (job != IntPtr.Zero) Job.Close(job); }

  /// <summary>One command line that the other side reads back as exactly these arguments.</summary>
  public static string Line(IEnumerable<string> args) => string.Join(" ", args.Select(Quote));
  /// <summary>The same for a command file, which only cmd can run: its own signs are held back, so that an argument stays an argument.</summary>
  public static string Batch(string file, IEnumerable<string> args) => "/d /s /c \"" + string.Join(" ", args.Select(a => Quote(a, true)).Prepend("\"" + file + "\"").Select(Hold)) + "\"";
  static string Hold(string s) { var b = new StringBuilder(); foreach (var c in s) { if ("()[]%!^\"`<>&|;, *?".IndexOf(c) >= 0) b.Append('^'); b.Append(c); } return b.ToString(); }
  static string Quote(string a) => Quote(a, false);
  static string Quote(string a, bool always) {
    if (!always && a.Length > 0 && a.IndexOfAny([' ', '\t', '\n', '\v', '"']) < 0) return a;
    var b = new StringBuilder("\""); var slashes = 0;
    foreach (var c in a) {
      if (c == '\\') { slashes++; continue; }
      b.Append('\\', c == '"' ? slashes * 2 + 1 : slashes); slashes = 0; b.Append(c);
    }
    return b.Append('\\', slashes * 2).Append('"').ToString();
  }

  static class Job {
    [StructLayout(LayoutKind.Sequential)] struct Basic { public long a, b; public uint Flags; public UIntPtr min, max; public uint count; public UIntPtr affinity; public uint priority, scheduling; }
    [StructLayout(LayoutKind.Sequential)] struct Extended { public Basic Basic; public ulong i0, i1, i2, i3, i4, i5; public UIntPtr m0, m1, m2, m3; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObjectW(IntPtr security, string? name);
    [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Extended info, int size);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll")] static extern bool TerminateJobObject(IntPtr job, uint code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    public static IntPtr Make(bool dies) {
      var j = CreateJobObjectW(IntPtr.Zero, null); if (j == IntPtr.Zero || !dies) return j;
      var x = new Extended(); x.Basic.Flags = 0x2000; SetInformationJobObject(j, 9, ref x, Marshal.SizeOf<Extended>()); return j;       // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    }
    public static void Add(IntPtr j, IntPtr p) => AssignProcessToJobObject(j, p);
    public static void End(IntPtr j) => TerminateJobObject(j, 1);
    public static void Close(IntPtr j) => CloseHandle(j);
  }
}
