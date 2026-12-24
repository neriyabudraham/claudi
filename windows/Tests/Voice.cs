// The ear without a microphone: words and seconds, then the real recognizer when its files are at hand.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace Claudi;

static partial class Tests {
  static void Meaning() {
    foreach (var (s, want) in new (string, string?)[] { ("היי קלודי", ""), ("היי קלודי, תפתח את כרום.", "תפתח את כרום"), ("קלודי מה השעה?", "מה השעה"), ("אמרתי משהו. קלאודי, תעצור", "תעצור"), ("הלו, קלודי", ""),
      ("Hey Claudi open the mail", "open the mail"), ("דיברתי עם קלודי אתמול", null), ("היי קלודינה מה נשמע", null), ("סתם שיחה בחדר", null), ("היי קלודי. לא משנה. היי קלודי, תבדוק מייל", "תבדוק מייל"), ("תגיד קלודי כמה זה שתיים ועוד שתיים", "כמה זה שתיים ועוד שתיים") })
      Is(Spoken.AfterWake(s) == want, "wake " + s + " -> " + (Spoken.AfterWake(s) ?? "null"));
    // As the recognizer really wrote it, out of 72 calls by three voices.
    foreach (var s in new[] { "אייקלודי", "האיקלודי", "האקלודית", "האי-קלאודי", "הייקלאודי", "היקלודי", "I cloudy", "איי קלדי", "האפלודי", "האקלוגיה", "הקלודי", "היי קלובי", "הייקודי", "האי-קלאוגי" }) Is(Spoken.AfterWake(s) == "", "near the name: " + s);
    foreach (var (s, want) in new[] { ("אייקלודית יפתח את הרשימה", "תפתח את הרשימה"), ("האייק לודי, תפתח לי את היומן של מחר", "תפתח לי את היומן של מחר"), ("אייקלוד היא, מה השעה", "מה השעה"), ("העיקלודי, מה השעה?", "מה השעה"), ("האקלודית, אתה שומע אותי?", "אתה שומע אותי"), ("טוב. האיקלודי, תעצור", "תעצור") })
      Is(Spoken.AfterWake(s) == want, "near the name: " + s + " -> " + (Spoken.AfterWake(s) ?? "null"));
    foreach (var s in new[] { "האקולוגית", "היי גלית, מה נשמע היום", "הוא היה כלום, ילדי הטוב", "היי אודי", "הקלות הזאת", "אני קולט אותך", "הלקוח היה בסדר", "האקלים השתנה", "אי אפשר להקליד", "הקלידי את הסיסמה", "היא הקלידה", "קלוד היא חברה", "הפלוגה הגיעה" }) Is(Spoken.AfterWake(s) == null, "not the name: " + s);
    Is(Spoken.IsStop("האיקלודי, תעצור"), "stop after a near name"); Is(Spoken.Voice("אייקלודי תשתוק") == false, "voice off after a near name");
    foreach (var s in new[] { "עצור", "תעצור!", "די", "רגע אחד", "קלודי תעצור", "stop", "מספיק עם זה" }) Is(Spoken.IsStop(s), "stop " + s);
    foreach (var s in new[] { "תעצור את המוזיקה", "די לדבר", "רגע אני בודק משהו", "", "תפתח חלון" }) Is(!Spoken.IsStop(s), "not stop " + s);
    foreach (var s in new[] { "תודה", "תודה רבה קלודי.", "אוקיי, תודה", "זהו זה", "ביי", "לילה טוב קלודי", "זה הכל" }) Is(Spoken.IsBye(s), "bye " + s);
    foreach (var s in new[] { "תודה שעזרת לי עם המייל", "תכתוב לו תודה", "זהו הקובץ" }) Is(!Spoken.IsBye(s), "not bye " + s);
    foreach (var s in new[] { "תשתוק", "היי קלודי תשתוק בבקשה", "אל תדבר", "תפסיק לדבר", "רק תתמלל לי", "בלי קול", "תכבה את הקול", "די לדבר", "תענה רק בכתב", "שקט" }) Is(Spoken.Voice(s) == false, "voice off " + s);
    foreach (var s in new[] { "אני לא שומע אותך", "לא שומע אותך", "תחזיר את הקול", "תדבר איתי", "למה אתה לא מדבר", "תחזור לדבר", "איפה הקול שלך?", "אני רוצה לשמוע אותך" }) Is(Spoken.Voice(s) == true, "voice on " + s);
    foreach (var s in new[] { "תגביר את הקול", "תחפש שיר בשם שקט", "תדבר עם דנה", "" }) Is(Spoken.Voice(s) == null, "voice neither " + s);
    Is(Spoken.Pause("תשלח לדנה את") > Spoken.Pause("תשלח לדנה הודעה"), "an open word waits longer"); Is(Spoken.Pause("מה השעה?") < .6, "a full question goes quickly");
  }

  /// A talk written down: words at a second, silence after it.
  sealed class Talk0 {
    public readonly List<string> Log = new(); public readonly Listener L = new(); double now, sound; string all = "";
    public Talk0() {
      L.Called = () => Log.Add("called"); L.Stop = () => Log.Add("stop"); L.Hush = () => Log.Add("hush"); L.Bye = () => Log.Add("bye"); L.Released = () => Log.Add("released"); L.Cut = () => all = "";
      L.Said = s => { Log.Add("said:" + s); }; L.Voice = on => Log.Add("voice:" + on);
    }
    public Talk0 Say(string s) { foreach (var w in s.Split(' ')) { Wait(.25, true); all = (all + " " + w).Trim(); L.Heard(all, now); } return this; }
    public Talk0 Wait(double s, bool loud = false) { for (var t = 0.0; t < s; t += .03) { now += .03; if (loud) sound = now; L.Tick(now, now - sound, now - sound > .25); } return this; }
    public Talk0 Work(bool on) { L.Working(on, now); return this; }
    public Talk0 Speak(string? s) { if (s != null) L.Own(s); L.Talking(s != null, now); return this; }
    public string Take() { var s = string.Join(" | ", Log); Log.Clear(); return s; }
  }
  static void Ear() {
    void Eq(Talk0 t, string want, string what) { var got = t.Take(); Is(got == want, what + ": " + got); }
    var t = new Talk0();
    Eq(t.Say("סתם שיחה בחדר על כל מיני דברים").Wait(3), "", "a talk in the room is not for him");
    Eq(t.Say("היי קלודי תפתח את כרום").Wait(1), "called | said:תפתח את כרום", "name and request in one breath");
    Eq(t.Work(true).Wait(3).Work(false).Wait(2).Say("ועכשיו את המייל").Wait(1), "said:ועכשיו את המייל", "goes on without the name");
    Eq(t.Wait(8), "released", "lets go after a while");
    Eq(t.Say("ועוד משהו אחר").Wait(3), "", "asleep again");
    t = new Talk0(); Eq(t.Say("היי קלודי").Wait(2).Say("מה השעה").Wait(1), "called | said:מה השעה", "the name first, the request after a breath");
    Eq(t.Say("תודה רבה").Wait(1).Say("משהו אחר").Wait(2), "bye", "thanks ends it");
    t = new Talk0(); Eq(t.Say("היי קלודי תשלח לדנה את").Wait(1).Say("הקובץ").Wait(1), "called | said:תשלח לדנה את הקובץ", "waits after an open word");
    t.Work(true); Eq(t.Wait(20).Say("משהו לא קשור בחדר").Wait(3), "", "a long job: the room is not for him"); Eq(t.Say("עצור"), "stop", "stop needs no name while he works");
    t.Work(false).Wait(20).Take(); Eq(t.Say("היי קלודי תבדוק מייל").Wait(1).Work(true).Say("תפסיק").Wait(1), "called | said:תבדוק מייל | stop", "stop that could have gone on");
    t = new Talk0(); t.Say("היי קלודי מה מזג האוויר").Wait(1).Take();
    Eq(t.Speak("בירושלים שש עשרה מעלות ובערב צפוי גשם קל").Say("בירושלים שש עשרה מעלות ובערב").Wait(1), "", "does not hear himself");
    Eq(t.Say("צפוי גשם קל").Speak(null).Wait(1.2), "", "nor the end of it"); Eq(t.Say("ומחר בבוקר").Wait(1), "said:ומחר בבוקר", "and then hears the next one");
    Eq(t.Speak("מחר בבוקר יהיה בהיר ונעים בכל הארץ").Say("מחר בבוקר יהיה").Say("עצור"), "stop", "stop over his own voice");
    t.Wait(1).Take(); Eq(t.Speak("יש לך שלוש פגישות ביומן מחר").Say("יש לך שלוש").Say("תפתח בבקשה חלון").Wait(1.2), "hush | said:תפתח בבקשה חלון", "talking over him makes him quiet");
    t = new Talk0(); Eq(t.Say("היי קלודי אל תדבר").Wait(1), "called | voice:False", "voice off"); t.L.Silent = true; Eq(t.Say("שקט").Wait(1), "stop", "quiet while he is quiet = stop"); Eq(t.Say("אני לא שומע אותך").Wait(1), "voice:True", "voice on");
    t = new Talk0(); for (var i = 0; i < 30; i++) t.Say("עוד ועוד מילים בטלוויזיה שלא נגמרות"); Eq(t.Say("היי קלודי תנמיך").Wait(1), "called | said:תנמיך", "the name inside endless talk");

    var v = new Level(); void For(double s, double db) { for (var x = 0.0; x < s; x += .03) v.Add(db, .03); }
    For(3, -62); Is(v.Quiet > 2.5, "a quiet room"); For(.03, -20); For(.3, -62); Is(v.Quiet > 3, "a click is not a voice"); For(.3, -35); Is(v.Sound && v.Loud > .4, "a voice"); For(.5, -61); Is(v.Quiet > .4 && v.Quiet < .6, "silence again");
    For(3, -45); Is(v.Quiet > 1.5, "a fan becomes the room: " + v.Quiet.ToString("0.0")); For(.5, -28); Is(v.Sound, "a voice over the fan");
    v = new Level(); For(20, -90); Is(v.Quiet > 15, "a dead line"); For(.2, -56); Is(v.Sound, "a soft voice"); For(.15, -72); For(.1, -56); Is(v.Sound, "the same word");
  }

  static float[] Wav(string path) {
    var b = File.ReadAllBytes(path); var at = 12; while (Encoding.ASCII.GetString(b, at, 4) != "data") at += 8 + BitConverter.ToInt32(b, at + 4);
    var wide = BitConverter.ToInt16(b, 34) / 8;   // 16-bit numbers, or 32-bit fractions
    var n = Math.Min(BitConverter.ToInt32(b, at + 4), b.Length - at - 8) / wide; var x = new float[n]; for (var i = 0; i < n; i++) x[i] = wide == 4 ? BitConverter.ToSingle(b, at + 8 + 4 * i) : BitConverter.ToInt16(b, at + 8 + 2 * i) / 32768f; return x;
  }
  /// The real recognizer: <folder>/model, <folder>/try/*.wav with what is said in <name>.txt. On Windows also <folder>/engine.
  static void Real(string folder) {
    var clock = System.Diagnostics.Stopwatch.StartNew();
    using var model = new Model(Path.Combine(folder, "model"), Directory.Exists(Path.Combine(folder, "engine")) ? Path.Combine(folder, "engine") : null);
    Console.WriteLine($"opened in {clock.ElapsedMilliseconds} ms, first {model.First / 16000.0:0.00} s, step {model.Step / 16000.0:0.00} s");
    var random = new Random(7); float[] Room(double s) { var x = new float[(int)(s * 16000)]; for (var i = 0; i < x.Length; i++) x[i] = (float)((random.NextDouble() - .5) * .0012); return x; }
    foreach (var wav in Directory.GetFiles(Path.Combine(folder, "try"), "*.wav").OrderBy(x => x)) {
      var log = new List<string>(); using var h = new Hearing(model); var L = h.Listener; double end = 0, said = 0; clock.Restart();
      L.Called = () => log.Add("called"); L.Stop = () => log.Add("stop"); L.Bye = () => log.Add("bye"); L.Voice = on => log.Add("voice:" + on);
      L.Said = s => { log.Add("said:" + s); said = h.Now; };
      var name = Path.GetFileNameWithoutExtension(wav); var sound = Room(1).Concat(Wav(wav)).ToArray(); end = sound.Length / 16000.0; if (!name.StartsWith("call", StringComparison.Ordinal)) L.Open(0);
      sound = sound.Concat(Room(4)).ToArray();
      for (var i = 0; i + Hearing.Block <= sound.Length; i += Hearing.Block) { var b = new float[Hearing.Block]; Array.Copy(sound, i, b, 0, b.Length); h.Add(b); }
      var want = File.Exists(Path.ChangeExtension(wav, ".txt")) ? File.ReadAllText(Path.ChangeExtension(wav, ".txt")).Trim() : ""; var got = string.Join(" | ", log);
      string plain; using (var f = model.Start()) { f.Feed(Wav(wav)); f.Feed(new float[32000]); while (f.Ready) f.Decode(); plain = f.Text; }
      var a = Spoken.Words(want); var best = a.Count(Spoken.Words(plain).Contains); var all = Spoken.Words(string.Join(" ", log.Select(x => x.Replace("said:", "")))); var right = a.Count(all.Contains);
      Is(right >= best - 1, "heard " + name + " | at once: " + plain); Console.WriteLine($"{name} right {right}/{best}/{a.Count} after {said - end:0.00} s, work {clock.ElapsedMilliseconds} ms of {sound.Length / 16} : {got}");
    }
  }
}
