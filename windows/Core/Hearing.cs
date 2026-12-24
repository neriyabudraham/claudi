// Sound to words, on this computer only. sherpa-onnx runs a small Hebrew model; what the microphone hears is never written and never sent.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace Claudi;

/// The recognizer. The fields below are its C header (2.0.4), in the same order.
sealed class Model : IDisposable {
  const string Lib = "sherpa-onnx-c-api";
  [StructLayout(LayoutKind.Sequential)] struct Config {
    public int Rate, Features;
    public IntPtr Encoder, Decoder, Joiner, ParaEncoder, ParaDecoder, Ctc, Tokens; public int Threads; public IntPtr Provider; public int Debug;
    public IntPtr Kind, Unit, Vocab, TokensText; public int TokensSize; public IntPtr Nemo, Tone, Kaldi;
    public IntPtr Method; public int Paths, Endpoint; public float Rule1, Rule2, Rule3; public IntPtr Hotwords; public float HotScore;
    public IntPtr Graph; public int GraphActive; public IntPtr RuleFsts, RuleFars; public float Blank; public IntPtr HotText; public int HotSize; public IntPtr Dict, Lexicon, HrFsts;
  }
  [DllImport(Lib)] static extern IntPtr SherpaOnnxCreateOnlineRecognizer(ref Config c);
  [DllImport(Lib)] static extern void SherpaOnnxDestroyOnlineRecognizer(IntPtr rec);
  [DllImport(Lib)] static extern IntPtr SherpaOnnxCreateOnlineStream(IntPtr rec);
  [DllImport(Lib)] static extern void SherpaOnnxDestroyOnlineStream(IntPtr s);
  [DllImport(Lib)] static extern void SherpaOnnxOnlineStreamAcceptWaveform(IntPtr s, int rate, float[] samples, int n);
  [DllImport(Lib)] static extern int SherpaOnnxIsOnlineStreamReady(IntPtr rec, IntPtr s);
  [DllImport(Lib)] static extern void SherpaOnnxDecodeOnlineStream(IntPtr rec, IntPtr s);
  [DllImport(Lib)] static extern IntPtr SherpaOnnxGetOnlineStreamResultAsJson(IntPtr rec, IntPtr s);
  [DllImport(Lib)] static extern void SherpaOnnxDestroyOnlineStreamResultJson(IntPtr json);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibraryEx(string path, IntPtr file, uint flags);

  public static readonly string[] Parts = { "encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt" }, Engine = { "onnxruntime.dll", "sherpa-onnx-c-api.dll" };
  static readonly object gate = new(); static bool loaded;
  IntPtr rec;
  /// Samples it needs before its first words, and between one step and the next.
  public int First { get; private set; }
  public int Step { get; private set; }

  /// `engine` = the folder of the two libraries, by full path: Windows keeps an old onnxruntime.dll of its own.
  public Model(string folder, string? engine) {
    lock (gate) {
      if (engine != null && !loaded) {
        foreach (var f in Engine) if (LoadLibraryEx(Path.Combine(engine, f), IntPtr.Zero, 0x1100) == IntPtr.Zero) throw new DllNotFoundException(f + " " + Marshal.GetLastWin32Error());
        loaded = true;
      }
      foreach (var p in Parts) if (!File.Exists(Path.Combine(folder, p))) throw new FileNotFoundException(p);
      // Plain names from inside the folder: a Hebrew user name in a path is not read the same way by every library.
      var back = Directory.GetCurrentDirectory(); var made = new List<IntPtr>();
      IntPtr S(string s) { var b = Encoding.UTF8.GetBytes(s + "\0"); var p = Marshal.AllocHGlobal(b.Length); Marshal.Copy(b, 0, p, b.Length); made.Add(p); return p; }
      try {
        Directory.SetCurrentDirectory(folder);
        var c = new Config { Rate = Hearing.Rate, Features = 80, Encoder = S(Parts[0]), Decoder = S(Parts[1]), Joiner = S(Parts[2]), Tokens = S(Parts[3]), Threads = Environment.ProcessorCount > 2 ? 2 : 1, Provider = S("cpu"), Kind = S("zipformer2"), Method = S("greedy_search"), Paths = 4 };
        rec = SherpaOnnxCreateOnlineRecognizer(ref c);
      } finally { Directory.SetCurrentDirectory(back); foreach (var p in made) Marshal.FreeHGlobal(p); }
      if (rec == IntPtr.Zero) throw new InvalidOperationException("the hearing model did not open");
    }
    // One silent round measures its step, and warms it up.
    using var s = Start(); var hush = new float[160]; var fed = 0;
    while (!s.Ready && fed < 160000) { s.Feed(hush); fed += 160; }
    First = fed; s.Decode();
    while (!s.Ready && fed < 320000) { s.Feed(hush); fed += 160; }
    Step = fed - First; if (Step <= 0) throw new InvalidOperationException("the hearing model does not move");
  }
  public Flow Start() => new(this);
  public void Dispose() { if (rec != IntPtr.Zero) SherpaOnnxDestroyOnlineRecognizer(rec); rec = IntPtr.Zero; }

  /// One stretch of sound.
  public sealed class Flow : IDisposable {
    readonly Model m; IntPtr s;
    internal Flow(Model model) { m = model; s = SherpaOnnxCreateOnlineStream(m.rec); }
    public void Feed(float[] samples) => SherpaOnnxOnlineStreamAcceptWaveform(s, Hearing.Rate, samples, samples.Length);
    public bool Ready => SherpaOnnxIsOnlineStreamReady(m.rec, s) != 0;
    public void Decode() => SherpaOnnxDecodeOnlineStream(m.rec, s);
    public string Text {
      get {
        var p = SherpaOnnxGetOnlineStreamResultAsJson(m.rec, s); if (p == IntPtr.Zero) return "";
        try { var n = 0; while (Marshal.ReadByte(p, n) != 0) n++; var b = new byte[n]; Marshal.Copy(p, b, 0, n); return Json.TryParse(Encoding.UTF8.GetString(b), out var j) ? j["text"].Text : ""; }
        finally { SherpaOnnxDestroyOnlineStreamResultJson(p); }
      }
    }
    public void Dispose() { if (s != IntPtr.Zero) SherpaOnnxDestroyOnlineStream(s); s = IntPtr.Zero; }
  }
}

/// Blocks of sound in, a conversation out. Silence costs nothing: the model runs only while somebody makes a sound.
/// Its clock is the sound itself, so a recording and a microphone behave the same.
sealed class Hearing : IDisposable {
  public const int Rate = 16000, Block = 480;
  const double Calm = .27;
  const int Before = 20, Late = Rate * 3 / 10;   // blocks kept from before a sound; how late the last word may come out
  readonly Model model; Model.Flow flow; long fed, steps, heard; bool settled = true, cut;
  readonly Queue<float[]> waiting = new(); readonly Queue<(long End, float[] Sound)> behind = new();
  public readonly Level Level = new(); public readonly Listener Listener = new();
  public double Now => heard / (double)Rate;

  public Hearing(Model m) { model = m; flow = m.Start(); Listener.Cut = () => cut = true; }

  public void Add(float[] block) {
    double sum = 0; foreach (var x in block) sum += x * x;
    heard += block.Length; Level.Add(10 * Math.Log10(sum / Math.Max(1, block.Length) + 1e-12), block.Length / (double)Rate);
    waiting.Enqueue(block);
    if (settled && !Level.Sound) while (waiting.Count > Before) waiting.Dequeue();
    else {
      settled = false;
      while (waiting.Count > 0 && !cut) { var b = waiting.Dequeue(); flow.Feed(b); fed += b.Length; behind.Enqueue((fed, b)); Run(); }
      if (!cut && Level.Quiet >= Calm) {
        // Push the last word out with silence, instead of waiting for the room to supply it.
        var goal = (fed + Late + model.Step - 1) / model.Step; var need = goal * model.Step + model.First - model.Step - fed;
        if (need > 0) { flow.Feed(new float[need]); fed += need; }
        Run(); if (!cut) { settled = true; behind.Clear(); }
      }
    }
    if (!cut) Listener.Tick(Now, Level.Quiet, settled);
    if (cut) Again();
  }
  void Run() {
    var moved = false;
    while (!cut && flow.Ready) { flow.Decode(); steps++; moved = true; Listener.Heard(flow.Text, Now); }
    if (moved) while (behind.Count > 0 && behind.Peek().End <= steps * model.Step) behind.Dequeue();
  }
  /// A new stretch. Sound that has not become words yet goes into it.
  void Again() {
    cut = false; flow.Dispose(); flow = model.Start(); fed = steps = 0;
    var rest = new List<float[]>(); foreach (var (_, b) in behind) rest.Add(b); rest.AddRange(waiting); behind.Clear(); waiting.Clear();
    foreach (var b in rest) waiting.Enqueue(b);
    if (rest.Count > 0 && Level.Quiet < Calm) settled = false;
  }
  public void Dispose() => flow.Dispose();
}
