// Ears: the microphone, and the thread that turns its sound into words. The sound stays in memory and goes nowhere.
using System;
using System.Collections.Concurrent;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;

namespace Claudi;

public enum Ear { Off, Opening, On, NoMicrophone, Blocked, Broken }

public sealed class Ears : IDisposable {
  [StructLayout(LayoutKind.Sequential, Pack = 1)] internal struct Format { public ushort Tag, Channels; public uint Rate, Bytes; public ushort Align, Bits, Extra; public static Format Pcm(int rate) => new() { Tag = 1, Channels = 1, Rate = (uint)rate, Bytes = (uint)rate * 2, Align = 2, Bits = 16 }; }
  [StructLayout(LayoutKind.Sequential)] internal struct Header { public IntPtr Data; public uint Length, Got; public IntPtr User; public uint Flags, Loops; public IntPtr Next, Reserved; }
  [DllImport("winmm")] static extern uint waveInGetNumDevs();
  [DllImport("winmm")] static extern uint waveInOpen(out IntPtr h, IntPtr id, ref Format f, IntPtr call, IntPtr at, uint flags);
  [DllImport("winmm")] static extern uint waveInPrepareHeader(IntPtr h, IntPtr head, uint size);
  [DllImport("winmm")] static extern uint waveInUnprepareHeader(IntPtr h, IntPtr head, uint size);
  [DllImport("winmm")] static extern uint waveInAddBuffer(IntPtr h, IntPtr head, uint size);
  [DllImport("winmm")] static extern uint waveInStart(IntPtr h);
  [DllImport("winmm")] static extern uint waveInReset(IntPtr h);
  [DllImport("winmm")] static extern uint waveInClose(IntPtr h);
  [DllImport("winmm")] static extern uint waveInMessage(IntPtr h, uint m, out uint a, out uint b);
  static readonly IntPtr Mapper = new(-1); const int Count = 64, Bytes = Hearing.Block * 2; static readonly int Size = Marshal.SizeOf<Header>();

  readonly string model, engine; readonly Thread thread; readonly ConcurrentQueue<Action<Hearing>> work = new(); readonly AutoResetEvent ring = new(false); readonly bool still; volatile bool stop; Ear state = Ear.Off;
  /// <summary>Sound that comes instead of the microphone, for trying things out on a computer that has none.</summary>
  internal readonly ConcurrentQueue<float[]> Instead = new();
  /// <summary>These come on the thread of the ear.</summary>
  public event Action<Ear>? Changed; internal event Action<Listener>? Born; public event Action<double>? Loud;
  public Ear State => state;

  /// <param name="still">No microphone: only what is put into Instead.</param>
  internal Ears(Parts parts, bool still = false) { model = parts.Folder; engine = parts.Engine; this.still = still; thread = new(Run) { IsBackground = true, Name = "ear", Priority = ThreadPriority.AboveNormal }; }
  public void Start() => thread.Start();
  /// <summary>Asks something of the listener, on its own thread.</summary>
  internal void Do(Action<Hearing> f) { work.Enqueue(f); ring.Set(); }
  void Is(Ear s) { if (state == s) return; state = s; Log.Write("ear: " + s); Changed?.Invoke(s); }

  void Run() {
    Model? m = null; Hearing? h = null;
    try {
      Is(Ear.Opening); m = new Model(model, engine); h = new Hearing(m); Born?.Invoke(h.Listener);
      if (still) Fake(h); else while (!stop) if (!Listen(h)) for (var i = 0; i < 20 && !stop; i++) { ring.WaitOne(100); Asked(h); }
    } catch (Exception e) { Log.Write("ear: " + e.GetType().Name + " " + e.Message); if (!stop) Is(Ear.Broken); }
    finally { h?.Dispose(); m?.Dispose(); if (stop) Is(Ear.Off); }
  }
  void Asked(Hearing h) { while (work.TryDequeue(out var f)) f(h); }
  int beat; void Hear(Hearing h, float[] b) { h.Add(b); if (++beat % 2 == 0) Loud?.Invoke(h.Level.Loud); }

  void Fake(Hearing h) {
    var t = System.Diagnostics.Stopwatch.StartNew(); long blocks = 0; Is(Ear.On);
    while (!stop) { Asked(h); if (t.ElapsedMilliseconds < blocks * 30) { Thread.Sleep(5); continue; } blocks++; Hear(h, Instead.TryDequeue(out var b) ? b : new float[Hearing.Block]); }
  }

  /// <summary>One opening of the microphone, until it goes away. Windows always gives the one that is chosen in its settings.</summary>
  bool Listen(Hearing h) {
    if (Denied) { Is(Ear.Blocked); return false; }
    if (waveInGetNumDevs() == 0) { Is(Ear.NoMicrophone); return false; }
    var f = Format.Pcm(Hearing.Rate); using var full = new AutoResetEvent(false); var chosen = Chosen();
    var wrong = waveInOpen(out var mic, Mapper, ref f, full.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, 0x50000);
    if (wrong != 0) { Log.Write("ear: the microphone did not open, " + wrong); Is(Denied ? Ear.Blocked : Ear.NoMicrophone); return false; }
    var heads = Marshal.AllocHGlobal(Size * Count); var data = Marshal.AllocHGlobal(Bytes * Count); var pcm = new short[Hearing.Block];
    try {
      for (var i = 0; i < Count; i++) { Marshal.StructureToPtr(new Header { Data = data + i * Bytes, Length = Bytes }, heads + i * Size, false); if (waveInPrepareHeader(mic, heads + i * Size, (uint)Size) != 0 || waveInAddBuffer(mic, heads + i * Size, (uint)Size) != 0) return false; }
      if (waveInStart(mic) != 0) return false; var all = new WaitHandle[] { full, ring }; var at = 0; long last = Environment.TickCount, look = last; double nothing = 0; bool sound = false;
      while (!stop) {
        WaitHandle.WaitAny(all, 200); Asked(h); long now = Environment.TickCount;
        while (!stop) {
          var head = Marshal.PtrToStructure<Header>(heads + at * Size); if ((head.Flags & 1) == 0) break; last = now;
          var n = (int)Math.Min(head.Got / 2, Hearing.Block); if (n > 0) Marshal.Copy(head.Data, pcm, 0, n); var b = new float[Hearing.Block]; var any = false; for (var i = 0; i < n; i++) { b[i] = pcm[i] / 32768f; any |= pcm[i] != 0; }
          if (waveInAddBuffer(mic, heads + at * Size, (uint)Size) != 0) return false; at = (at + 1) % Count;
          // A microphone that Windows keeps from us gives perfect silence. A real one never does.
          if (any) { nothing = 0; if (!sound) { sound = true; Is(Ear.On); } } else if ((nothing += .03) > 4) { nothing = 0; if (Denied) { Is(Ear.Blocked); return false; } if (!sound) { sound = true; Is(Ear.On); Log.Write("ear: the microphone is silent"); } }
          Hear(h, b); Asked(h);
        }
        if (now - last > 2500) { Log.Write("ear: the microphone stopped"); return true; }
        if (now - look > 3000) { look = now; if (Denied) { Is(Ear.Blocked); return false; } if (Chosen() != chosen) { Log.Write("ear: another microphone"); return true; } }
      }
      return true;
    } finally {
      waveInReset(mic); for (var i = 0; i < Count; i++) waveInUnprepareHeader(mic, heads + i * Size, (uint)Size); waveInClose(mic); Marshal.FreeHGlobal(heads); Marshal.FreeHGlobal(data);
    }
  }
  static uint Chosen() => waveInMessage(Mapper, 0x2015, out var id, out _) == 0 ? id : uint.MaxValue;
  /// <summary>The switches of Windows: microphone for this computer, for this user, and for programs that are not from the store.</summary>
  public static bool Denied { get {
    const string at = @"SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";
    static bool No(RegistryKey root, string path) { try { using var k = root.OpenSubKey(path); return k?.GetValue("Value") as string == "Deny"; } catch (Exception e) when (e is System.Security.SecurityException or UnauthorizedAccessException or IOException) { return false; } }
    return No(Registry.LocalMachine, at) || No(Registry.CurrentUser, at) || No(Registry.CurrentUser, at + @"\NonPackaged");
  } }
  public void Dispose() { stop = true; ring.Set(); if (thread.IsAlive && Thread.CurrentThread != thread) thread.Join(3000); }
}
