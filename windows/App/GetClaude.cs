// GetClaude: puts the Claude app on the computer when it is the mind and is not there. The file comes from Anthropic's own address (Core/Bring.cs), and runs only when Anthropic signed it.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

static class Maker {
  /// <summary>Whether Windows trusts the signature on the file, and it is Anthropic's.</summary>
  public static bool Anthropic(string file) { try { return Trusted(file) && Its(X509Certificate.CreateFromSignedFile(file).Subject); } catch (CryptographicException) { return false; } }
  internal static bool Its(string subject) => ("," + subject.Replace(", ", ",") + ",").IndexOf(",O=\"Anthropic,PBC\",", StringComparison.Ordinal) >= 0;
  static bool Trusted(string file) {
    var f = new FileInfoW { Size = (uint)Marshal.SizeOf<FileInfoW>(), Path = file }; var at = Marshal.AllocHGlobal(Marshal.SizeOf<FileInfoW>()); Marshal.StructureToPtr(f, at, false);
    try {
      var d = new Data { Size = (uint)Marshal.SizeOf<Data>(), Ui = 2, Choice = 1, File = at, Action = 1, Flags = 0x80 }; var how = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE"); // no window, one file, the whole chain
      var r = WinVerifyTrust(new IntPtr(-1), ref how, ref d); d.Action = 2; WinVerifyTrust(new IntPtr(-1), ref how, ref d); if (r != 0) Log.Write("signature: 0x" + r.ToString("X8")); return r == 0;
    } finally { Marshal.DestroyStructure<FileInfoW>(at); Marshal.FreeHGlobal(at); }
  }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct FileInfoW { public uint Size; [MarshalAs(UnmanagedType.LPWStr)] public string Path; public IntPtr Handle, Known; }
  [StructLayout(LayoutKind.Sequential)] struct Data { public uint Size; public IntPtr Policy, Sip; public uint Ui, Revoke, Choice; public IntPtr File; public uint Action; public IntPtr State, Url; public uint Flags, Context; public IntPtr Signature; }
  [DllImport("wintrust")] static extern int WinVerifyTrust(IntPtr window, ref Guid how, ref Data d);
}

public sealed partial class Stage {
  sealed class Foreign : Exception; sealed class Failed(string why) : Exception(why);
  /// <summary>The download of the Claude app that is going on, how far it got, whether it is being put in its place by now, and what went wrong the last time.</summary>
  internal CancellationTokenSource? bringing; internal double part; internal bool placing; internal string? sad; bool brought;
  /// <summary>The processor itself. .NET answers x64 on an ARM computer, because Claudi runs there as an x64 program.</summary>
  internal static string Arch { get { try { if (IsWow64Process2(new IntPtr(-1), out _, out var real)) return real == 0xAA64 ? "arm64" : "x64"; } catch (EntryPointNotFoundException) { } return "x64"; } }
  [DllImport("kernel32")] static extern bool IsWow64Process2(IntPtr p, out ushort its, out ushort real);

  /// <summary>The Claude app is the mind and is not on the computer: it is fetched by itself. Once in a run, and not for someone who had it joined and took it off since, unless they choose it again.</summary>
  internal void Missed(bool chosen = false) {
    if (!chosen && Alone && Claude.Here) Sweep(Path.Combine(store.Folder, "claude-app"));
    if (chosen) brought = false; if (!Alone || brought || store.Text("brain") != "app" || Claude.Here || !chosen && store.Text("claudeAppJoined").Length > 0) return; brought = true; Bring();
  }
  /// <summary>Hundreds of megabytes that nobody needs once Claude is here.</summary>
  void Sweep(string from) => _ = Task.Run(async () => { for (var i = 0; i < 240; i++) { if (Claudi.Bring.Clear(from)) return; await Task.Delay(500); } Log.Write("claude app: the download is still held, the next start takes it away"); });
  internal void Quit() { if (!placing) bringing?.Cancel(); }
  internal async void Bring() {
    if (bringing != null || Claude.Here) return; var stop = bringing = new(); part = 0; placing = false; sad = null; options?.Fresh(); var to = Path.Combine(store.Folder, "claude-app"); Log.Write("claude app: fetching it, " + Arch);
    try {
      var file = await Task.Run(() => new Claudi.Bring(to).Get(Arch, v => part = v, stop.Token)); stop.Token.ThrowIfCancellationRequested(); placing = true; options?.Fresh();
      await Task.Run(() => Place(file)); Sweep(to);
      Log.Write("claude app: it is here");
    } catch (OperationCanceledException) when (stop.IsCancellationRequested) { Log.Write("claude app: stopped"); }
    catch (Exception e) {
      Log.Write("claude app: " + e.GetType().Name + ", " + e.Message);
      sad = e switch {
        Claudi.Bring.NoRoom => "אין מספיק מקום פנוי בכונן. צריך בערך 2 ג״ב.", Foreign => "הקובץ שהגיע לא חתום על ידי Anthropic, ולכן הוא לא הותקן.",
        Win32Exception { NativeErrorCode: 1223 } => "בלי האישור של Windows אי אפשר להתקין את Claude.",
        HttpRequestException or IOException or TimeoutException or OperationCanceledException => "ההורדה נקטעה. כדאי לבדוק את החיבור לאינטרנט ולנסות שוב.", _ => "ההתקנה של Claude לא הצליחה. אפשר לנסות שוב, או להוריד אותה מהאתר." };
    } finally { bringing = null; placing = false; stop.Dispose(); }
    if (sad == null && Claude.Here && store.Text("brain") == "app") Join(true, true); options?.Fresh();
  }
  void Place(string file) {
    using (var held = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read)) {          // what was looked at is what runs
      if (!Maker.Anthropic(file)) { held.Dispose(); File.Delete(file); throw new Foreign(); }
      Process? p; try { p = Process.Start(new ProcessStartInfo(file, "--silent") { UseShellExecute = false }); }
      catch (Win32Exception e) when (e.NativeErrorCode == 740) { p = Process.Start(new ProcessStartInfo(file, "--silent") { UseShellExecute = true }); } // it wants the permission of whoever manages the computer
      using (p) {
        var t = Stopwatch.StartNew(); while (p is { HasExited: false }) { if (t.Elapsed.TotalMinutes > 10) throw new Failed("it did not end"); Thread.Sleep(300); }
        // it may go on in another process after it ended
        t.Restart(); while (!Claude.Here) { if (t.Elapsed.TotalSeconds > (p is { ExitCode: 0 } ? 180 : 10)) throw new Failed("it ended with " + p?.ExitCode + ", and Claude is not here"); Thread.Sleep(500); }
        Log.Write("claude app: the installer ended with " + p?.ExitCode);
      }
    }
  }
}
