// Mouth: says sentences aloud with a voice that is on this computer. Each one becomes sound first, so the face can move with it and a word is enough to stop it.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

namespace Claudi;

public sealed class Mouth : IDisposable {
  [DllImport("winmm")] static extern uint waveOutOpen(out IntPtr h, IntPtr id, ref Ears.Format f, IntPtr call, IntPtr at, uint flags);
  [DllImport("winmm")] static extern uint waveOutPrepareHeader(IntPtr h, IntPtr head, uint size);
  [DllImport("winmm")] static extern uint waveOutUnprepareHeader(IntPtr h, IntPtr head, uint size);
  [DllImport("winmm")] static extern uint waveOutWrite(IntPtr h, IntPtr head, uint size);
  [DllImport("winmm")] static extern uint waveOutReset(IntPtr h);
  [DllImport("winmm")] static extern uint waveOutClose(IntPtr h);
  const int Rate = 22050;
  readonly Queue<(string Words, int Turn)> line = new(); readonly AutoResetEvent ring = new(false); readonly Thread thread; readonly string language; volatile int turn; volatile bool stop; volatile bool found, looked;
  /// <summary>These come on the thread of the mouth: a sentence just before it is heard, whether it is talking, how loud it is now (0 to 1).</summary>
  public event Action<string>? Saying; public event Action<bool>? Talking; public event Action<double>? Loud;
  /// <param name="language">The language of the voice as Windows writes it: 40D is Hebrew, 409 English.</param>
  public Mouth(string language = "40D") { this.language = language; thread = new(Run) { IsBackground = true, Name = "mouth" }; thread.SetApartmentState(ApartmentState.STA); thread.Start(); }
  public void Say(string s) { lock (line) line.Enqueue((s, turn)); ring.Set(); }
  public void Hush() { lock (line) { turn++; line.Clear(); } ring.Set(); }

  static IEnumerable<dynamic> Voices() {
    foreach (var where in new[] { "Speech_OneCore", "Speech" }) {
      var all = new List<dynamic>(); try { dynamic c = Activator.CreateInstance(Type.GetTypeFromProgID("SAPI.SpObjectTokenCategory")!)!; c.SetId(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\" + where + @"\Voices", false); foreach (var t in c.EnumerateTokens("", "")) all.Add(t); } catch (Exception e) { Log.Write("mouth: " + where + " " + e.GetType().Name); }
      foreach (var t in all) yield return t;
    }
  }
  static bool Speaks(dynamic token, string language) { try { return ((string)token.GetAttribute("Language")).Split(';').Any(x => x.Trim().TrimStart('0').Equals(language, StringComparison.OrdinalIgnoreCase)); } catch (Exception e) when (e is COMException or Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { return false; } }
  /// <summary>Whether the computer has a voice in this language.</summary>
  public static bool Has(string language = "40D") { var ok = false; var t = new Thread(() => ok = Voices().Any(v => Speaks(v, language))) { IsBackground = true }; t.SetApartmentState(ApartmentState.STA); t.Start(); return t.Join(8000) && ok; }

  void Run() {
    dynamic? voice = null; var talking = false;
    while (!stop) {
      (string Words, int Turn) next; bool any; lock (line) { any = line.Count > 0; next = any ? line.Dequeue() : default; }
      if (!any) { if (talking) { talking = false; Loud?.Invoke(0); Talking?.Invoke(false); } ring.WaitOne(); continue; }
      try {
        if (voice == null) { var token = Voices().FirstOrDefault(v => Speaks(v, language)); looked = true; if (token == null) { found = false; Log.Write("mouth: no voice for " + language); lock (line) line.Clear(); continue; } found = true; voice = Activator.CreateInstance(Type.GetTypeFromProgID("SAPI.SpVoice")!)!; voice.Voice = token; voice.Rate = 2; }
        var sound = Trim(Make(voice, next.Words)); if (next.Turn != turn || sound.Length == 0) continue;
        if (!talking) { talking = true; Talking?.Invoke(true); } Saying?.Invoke(next.Words); Play(sound, next.Turn);
      } catch (Exception e) { Log.Write("mouth: " + e.GetType().Name + " " + e.Message); voice = null; }
    }
  }
  public bool Missing => looked && !found;
  /// <summary>The sound of these words, 22050 a second, without playing it. Empty when there is no such voice.</summary>
  internal static short[] Read(string words, string language = "40D") {
    short[] r = []; var t = new Thread(() => { try { var token = Voices().FirstOrDefault(v => Speaks(v, language)); if (token == null) return; dynamic voice = Activator.CreateInstance(Type.GetTypeFromProgID("SAPI.SpVoice")!)!; voice.Voice = token; r = Trim(Make(voice, words)); } catch (Exception e) { Log.Write("mouth: " + e.GetType().Name + " " + e.Message); } }) { IsBackground = true };
    t.SetApartmentState(ApartmentState.STA); t.Start(); t.Join(20000); return r;
  }
  static short[] Make(dynamic voice, string words) {
    dynamic s = Activator.CreateInstance(Type.GetTypeFromProgID("SAPI.SpMemoryStream")!)!; s.Format.Type = 22; voice.AudioOutputStream = s;
    // 16: these are words, not a script with tags in it.
    voice.Speak(words, 16); var b = (byte[])s.GetData(); var pcm = new short[b.Length / 2]; Buffer.BlockCopy(b, 0, pcm, 0, pcm.Length * 2); return pcm;
  }
  /// <summary>Voices leave quiet around a sentence. A tenth of a second is enough.</summary>
  static short[] Trim(short[] s) { int a = 0, b = s.Length; while (a < b && Math.Abs((int)s[a]) < 90) a++; while (b > a && Math.Abs((int)s[b - 1]) < 90) b--; if (a == b) return []; a = Math.Max(0, a - Rate / 50); b = Math.Min(s.Length, b + Rate / 10); var r = new short[b - a]; Array.Copy(s, a, r, 0, r.Length); return r; }

  void Play(short[] s, int mine) {
    var f = Ears.Format.Pcm(Rate); using var done = new AutoResetEvent(false); var wrong = waveOutOpen(out var h, new IntPtr(-1), ref f, done.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, 0x50000); if (wrong != 0) { Log.Write("mouth: no loudspeaker, " + wrong); return; }
    var size = Marshal.SizeOf<Ears.Header>(); var data = Marshal.AllocHGlobal(s.Length * 2); var head = Marshal.AllocHGlobal(size);
    try {
      Marshal.Copy(s, 0, data, s.Length); Marshal.StructureToPtr(new Ears.Header { Data = data, Length = (uint)s.Length * 2 }, head, false); if (waveOutPrepareHeader(h, head, (uint)size) != 0 || waveOutWrite(h, head, (uint)size) != 0) return;
      var t = System.Diagnostics.Stopwatch.StartNew(); var most = s.Length * 1000L / Rate + 1500;
      while (!stop && mine == turn && t.ElapsedMilliseconds < most) {
        if ((Marshal.PtrToStructure<Ears.Header>(head).Flags & 1) != 0) break;
        int at = (int)(t.ElapsedMilliseconds * Rate / 1000), n = 0; double sum = 0; for (var i = Math.Max(0, at - 400); i < Math.Min(s.Length, at + 400); i++, n++) sum += (double)s[i] * s[i]; Loud?.Invoke(n == 0 ? 0 : Math.Min(1, Math.Sqrt(sum / n) / 6000)); done.WaitOne(33);
      }
    } finally { waveOutReset(h); waveOutUnprepareHeader(h, head, (uint)size); waveOutClose(h); Marshal.FreeHGlobal(head); Marshal.FreeHGlobal(data); }
  }
  public void Dispose() { stop = true; Hush(); }
}
