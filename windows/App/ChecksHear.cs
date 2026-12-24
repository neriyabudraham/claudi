// The way to being heard, as a user goes it: the offer, the real download, the real recognizer, a voice of Windows. Only the microphone is played by recordings.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed partial class Checks {
  readonly List<string> heard = []; int Percent => Regex.Match(stage.Card.Doing, @"(\d+)%") is { Success: true } m ? int.Parse(m.Groups[1].Value) : -1;

  async Task Download() {
    const string start = "להפעיל שמיעה", more = "להמשיך את ההורדה"; var s = stage.Sound; var card = stage.Card; s.Still = true; s.Catch = x => { heard.Add(x); return true; };
    stage.Hear(false); await Task.Delay(500); Is("the hearing is offered, with its size", card.Buttons.Contains(start) && card.Shown.Contains("מ״ב"), card.Shown); Shot("ear-offer");
    var t = Stopwatch.StartNew(); card.Press(start); Is("the download tells how far it is", await Until(() => Percent >= 3, 40), card.Doing); Shot("ear-percent"); stage.Halt(); var at = Percent;
    if (await Until(() => card.Buttons.Contains(more) || s.State != Ear.Off, 15) && card.Buttons.Contains(more)) {
      Is("it stops when asked and offers to go on", !s.Parts.Ready && card.Shown.Contains("הופסקה"), card.Shown); Shot("ear-stopped"); card.Press(more); await Until(() => Percent >= 0, 30); Note("stopped at " + at + "%", "went on from " + Percent + "%");
    } else Note("the download ended before it could be stopped", at + "%");
    Is("the hearing is open after the download", await Until(() => s.State == Ear.On, 100), s.State + ", " + t.ElapsedMilliseconds + " ms, " + card.Shown); await Task.Delay(400); Shot("ear-open");
    Is("the licenses are beside the files", File.Exists(Path.Combine(s.Parts.Folder, "LICENSES.txt")) && !Directory.GetFiles(s.Parts.Folder, "*.part").Any(), string.Join(" ", Directory.GetFiles(s.Parts.Folder).Select(Path.GetFileName)));
  }

  /// <summary>Sound at 16000 a second, in the pieces of the ear.</summary>
  double Feed(params float[][] all) { var one = all.SelectMany(x => x).ToArray(); for (var i = 0; i < one.Length; i += Claudi.Hearing.Block) { var b = new float[Claudi.Hearing.Block]; Array.Copy(one, i, b, 0, Math.Min(b.Length, one.Length - i)); stage.Sound.Ears!.Instead.Enqueue(b); } return one.Length / 16.0; }
  static float[] Room(double seconds) => new float[(int)(seconds * 16000)];
  static float[] Clip(string path) { var b = File.ReadAllBytes(path); var at = 12; while (System.Text.Encoding.ASCII.GetString(b, at, 4) != "data") at += 8 + BitConverter.ToInt32(b, at + 4); var n = Math.Min(BitConverter.ToInt32(b, at + 4), b.Length - at - 8) / 2; var r = new float[n]; for (var i = 0; i < n; i++) r[i] = BitConverter.ToInt16(b, at + 8 + i * 2) / 32768f; return r; }
  static float[] Lower(short[] s) { var r = new float[(int)(s.Length * 16000L / 22050)]; for (var i = 0; i < r.Length; i++) { var x = i * 22050.0 / 16000; var k = (int)x; var f = x - k; r[i] = (float)((s[k] * (1 - f) + s[Math.Min(k + 1, s.Length - 1)] * f) / 32768); } return r; }
  static double Alike(string want, string got) { var w = Regex.Matches(want, @"[\p{L}\p{N}]+").Cast<Match>().Select(m => m.Value).ToList(); return w.Count(x => got.Contains(x)) / (double)w.Count; }

  async Task Hearing(string clips) {
    var s = stage.Sound; var card = stage.Card; if (s.State != Ear.On) { Is("the ear is open", false, s.State.ToString()); return; }
    string Want(string n) => File.ReadAllText(Path.Combine(clips, n + ".txt")); float[] Sound(string n) => Clip(Path.Combine(clips, n + ".wav")); using var me = Process.GetCurrentProcess();
    async Task<double> Work(double seconds) { me.Refresh(); var a = me.TotalProcessorTime; await Task.Delay((int)(seconds * 1000)); me.Refresh(); return (me.TotalProcessorTime - a).TotalSeconds / seconds * 100; }
    Note("processor while the room is quiet", Math.Round(await Work(4)) + "% of one core");
    Feed(Sound("trip"), Room(1.5)); await Task.Delay(6000); Is("talk that does not begin with the name is left alone", heard.Count == 0 && !s.IsOpen, string.Join(" | ", heard));

    async Task One(string name, bool open) {
      if (open) s.Open(); var before = heard.Count; var t = Stopwatch.StartNew(); var length = Feed(Room(.4), Sound(name)); var live = await Until(() => card.Heard.Length > 3, length / 1000); var first = t.ElapsedMilliseconds;
      var work = await Work(1); Shot("ear-" + name); var ended = await Until(() => heard.Count > before, 12); var late = t.ElapsedMilliseconds - length; var got = heard.LastOrDefault() ?? "";
      Is("the words show while they are said", live, first + " ms, " + card.Heard); Is("the sentence is understood: " + name, ended && Alike(Want(name), got) >= .6, Math.Round(Alike(Want(name), got), 2) + " «" + got + "» for «" + Want(name) + "»");
      Is("it comes soon after the last word", ended && late < 2500, Math.Round(late) + " ms, processor " + Math.Round(work) + "% of one core");
    }
    await One("trip", true); Is("the ear stays open for one more", s.IsOpen); await One("dam", false); await One("cedar", false);
    var n = heard.Count; Is("the ear closes by itself in the quiet", await Until(() => !s.IsOpen, 15)); Feed(Sound("dam"), Room(1)); await Task.Delay(6000); Is("and then it hears only its name", heard.Count == n && !s.IsOpen, string.Join(" | ", heard.Skip(n)));
  }

  async Task Voice(string clips, bool brain) {
    var s = stage.Sound; var store = stage.Agent.Store; var spoke = new List<bool>(); s.Talking += spoke.Add;
    var pcm = await Task.Run(() => Mouth.Read("Good morning. The report is ready.", "409")); Is("a voice of Windows is turned into sound", pcm.Length > 22050 && pcm.Max(x => Math.Abs((int)x)) > 3000, pcm.Length / 22.05 + " ms");
    store.Set("voice", true); s.Tongue("409"); s.Say("Good morning."); Is("a sentence is said, and ends", await Until(() => spoke.Contains(true) && !spoke.LastOrDefault(), 15), string.Join(" ", spoke));
    if (Log.Path != null && File.ReadAllText(Log.Path).Contains("no loudspeaker")) Note("this computer has no loudspeaker", "the sound itself was not played"); s.Tongue("40D"); store.Set("voice", false);

    if (brain && Brain.Installed() != null) {
      s.Catch = null; stage.Agent.Start(); s.Open(); var t = Stopwatch.StartNew(); var length = Feed(Room(.4), Clip(Path.Combine(clips, "trip.wav"))); var began = await Until(() => stage.Busy, 15); var sent = t.ElapsedMilliseconds - length; await Until(() => !stage.Busy, 60);
      Is("a request that was said is done like one that was written", began && stage.Card.Shown.Length > 0, Math.Round(sent) + " ms after the last word, all in " + t.ElapsedMilliseconds + " ms, " + stage.Card.Shown); Shot("ear-done"); s.Catch = x => { heard.Add(x); return true; };
    }

    // Windows brings its Hebrew voice from its own servers, and not every computer of the tests gives it.
    if (!await Task.Run(() => Mouth.Has())) { using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(150)); var t = Stopwatch.StartNew(); var wrong = await Setup.Voice(stop.Token); Note("adding the Hebrew voice", (wrong ?? "added") + ", " + t.ElapsedMilliseconds + " ms"); }
    if (!await Task.Run(() => Mouth.Has())) { Note("no Hebrew voice here", "the whole circle was not tried"); return; }
    await Until(() => !s.IsOpen, 15);
    foreach (var (say, want) in new[] { ("היי קלודי, תפתח את היומן של מחר", "היומן"), ("קלודי, כמה הודעות חדשות יש לי", "הודעות") }) {
      var sound = await Task.Run(() => Mouth.Read(say)); var n = heard.Count; Feed(Room(.5), Lower(sound), Room(.5)); var ok = await Until(() => heard.Count > n, sound.Length / 22050.0 + 12); Is("called by its name in the voice of Windows: " + say, ok && heard.Last().Contains(want), ok ? heard.Last() : "nothing, " + stage.Card.Heard); await Until(() => !s.IsOpen, 15);
    }
    store.Set("voice", true); spoke.Clear(); s.Say("בוקר טוב. הדוח מוכן."); Is("it answers in Hebrew", await Until(() => spoke.Contains(true) && !spoke.LastOrDefault(), 20), string.Join(" ", spoke)); store.Set("voice", false);
  }
}
