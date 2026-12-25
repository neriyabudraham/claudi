// Who is being talked to and when a sentence is over. Only words and seconds go in, so all of it is tested without a microphone.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace Claudi;

/// What a few words mean before anyone thinks about them: the name, "stop", "thanks", "be quiet".
static class Spoken {
  const RegexOptions Plain = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
  const string Name = "(?:קלאודיה|קלודיה|קלאודי|קלוודי|קלודית|קלודי|claudie|claudi|claudy|cloudy)";
  const string Call = "(?:היי|הי|אי|איי|האי|הלו|hey|hi|אהלן|שמע|שמעי|תגיד|תגידי|בוקר טוב|ערב טוב)";
  // The recognizer never met the name, so it writes it in many ways, often glued to the call before it ("האיקלודי", "אייקלודית"). None of these is a word of its own.
  const string Glue = @"[\s,\-־]*",
    Near = "[האע]{1,2}י{0,2}" + Glue + "(?:קלא?ו{1,2}ד(?:י[הת]?)|קלו[גב]י[הת]?|קלאוגי[הת]?|קלדי|[פכ]לודי|קלוד היא)|[האע]{1,2}י{1,2}" + Glue + "קודי",
    First = "(?:אני|i|האייק|אייק|הייק)" + Glue + "(?:קלודי|לודי|cloudy)";
  static readonly Regex Wake = new(@"(?:(?:^|[\s,.!?""])" + Call + @",?\s+" + Name + @"|(?:^|[.!?]\s*)" + Name + @"|(?:^|[\s,.!?])(?:" + Near + @")|(?:^|[.!?]\s*)" + First + @")(?=[\s,.!?]|$)", Plain);
  static readonly Regex Thanks = new(@"^\s*(?:(?:אוקיי|אוקי|טוב|מעולה|סבבה|יופי|אחלה)[,.]?\s*)?(?:תודה(?: רבה)?(?: לך)?(?:,? " + Name + @")?|תודה,? זהו|זהו(?: זה)?|ביי(?: ביי)?(?:,? " + Name + @")?|להתראות|אתה משוחרר|משוחרר|לך לישון|לילה טוב(?:,? " + Name + @")?|זה הכל|לא צריך כלום)[.! ]*$", Plain);
  static readonly HashSet<string> Halt = new() { "עצור", "תעצור", "עצרי", "סטופ", "stop", "די", "מספיק", "רגע", "שקט", "תפסיק" }, HaltMore = new() { "אחד", "עם", "זה" };
  static readonly HashSet<string> Open = new("ו או של את עם על אל ל ב ש כי אם אז גם אבל וגם כמו לפני אחרי בתוך אה אמ אממ ואז בשביל כדי שלי הזה איזה תפתח תחפש תשלח תכתוב לי לו לה and the to".Split(' '));

  /// What followed the name, "" when nothing did yet, null when nobody was called.
  public static string? AfterWake(string s) {
    var all = Wake.Matches(s); if (all.Count == 0) return null;
    var m = all[all.Count - 1]; var rest = s.Substring(m.Index + m.Length);
    // "קלודי תפתח" comes back as "קלודית יפתח": the letter goes home.
    if (m.Value.EndsWith("ת", StringComparison.Ordinal) && rest.StartsWith(" י", StringComparison.Ordinal)) rest = "ת" + rest.Substring(2);
    return rest.Trim(' ', ',', '.', '!', '?', '־', '-', '\n');
  }

  public static List<string> Words(string s) => Regex.Replace(Regex.Replace(s.ToLowerInvariant(), "[\u0591-\u05c7'\"״׳`]", ""), @"[^\p{L}\p{N}]+", " ").Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).ToList();

  static readonly Regex Panel = new("^(?:(?:תפתח|פתח|תפתחי|תראה|תראי|תציג|איפה|open|show|show me|where are)(?: לי)?(?: בבקשה)? )?(?:(?:את )?(?:ה)?(?:הגדרות|הגדרה)(?: של)? (?:קלודי|קלאודי|שלך)|(?:the )?(?:claudi|claudi s|claudis|your) settings)(?: בבקשה| please)?$", Plain);
  /// <summary>Claudi's own settings. "תפתח הגדרות" alone may well be those of Windows, and goes to Claude.</summary>
  public static bool IsSettings(string s) => Panel.IsMatch(string.Join(" ", Words(AfterWake(s) is { Length: > 0 } rest ? rest : s)));

  public static bool IsStop(string s) {
    var w = Words(AfterWake(s) ?? s).Where(x => x is not ("קלודי" or "קלאודי" or "היי")).ToList();
    return w.Count is > 0 and < 4 && Halt.Contains(w[0]) && w.All(x => Halt.Contains(x) || HaltMore.Contains(x));
  }
  /// "די" may turn into "די לדבר", so these wait for the end of the sentence.
  public static bool MayGoOn(string s) => Words(s).LastOrDefault() is "תפסיק" or "די" or "מספיק" or "רגע";
  public static bool IsBye(string s) => Thanks.IsMatch(s);

  /// How long a silence ends the sentence: short after a full one, longer after a word that asks for another.
  public static double Pause(string s) {
    var w = Words(s); if (w.Count == 0) return 1;
    if (Open.Contains(w[w.Count - 1])) return w.Count < 3 ? 1 : 1.25;
    var end = s.TrimEnd(); if (end.EndsWith(",", StringComparison.Ordinal)) return 1.1;
    if (w.Count == 1) return .75;
    return end.EndsWith("?", StringComparison.Ordinal) || end.EndsWith(".", StringComparison.Ordinal) ? .5 : .62;
  }

  static readonly HashSet<string> Lead = new("היי הי הלו קלודי קלאודי אוקיי אוקי טוב יאללה בסדר אז עכשיו רגע סליחה תקשיב אה אממ נו אחי בבקשה מעולה סבבה".Split(' ')),
    Trail = new("בבקשה קלודי קלאודי תודה עכשיו רגע כבר נו שנייה שניה אחי טוב אוקיי".Split(' '));
  static readonly Regex Off = Whole(@"תשתוק|שתוק|תשתקי?|שתקי|תסתום(?: את הפה)?|סתום|ש{2,}|ב?שקט|תהיה? ב?שקט|תהיי ב?שקט|היה ב?שקט|תשתוק ו?(?:רק )?(?:תכתוב|תתמלל)(?: לי)?|בלי (?:קול|דיבורים|לדבר)|(?:תעבור|עבור|תחזור|חזור) ל(?:טקסט|כתב|תמלול)(?: בלבד)?|רק (?:תכתוב|תמלול|טקסט|כתב|כתוב|בכתב|תתמלל|לכתוב|לתמלל)(?: לי)?|(?:תענה|תכתוב|תתמלל|תגיב)(?: לי)? רק (?:בכתב|בטקסט|בכתיבה)|(?:תענה|תגיב)(?: לי)? (?:בכתב|בטקסט)(?: בלבד)?|(?:תפסיק|די|מספיק|תחדל)(?: כבר)? (?:לדבר|עם הקול|עם הדיבורים|לדבר איתי)|אל תדברי?(?: איתי)?|לא לדבר|(?:תכבה|כבה|תסגור|תבטל|תשתיק|תעצור)(?: לי)? את (?:הקול|הדיבור|הדיבורים|עצמך)(?: שלך)?|תשתיק עצמך|(?:אני )?לא רוצה (?:לשמוע אותך|שתדבר|קול)|mute|be quiet|shut up|stop talking"),
    On = Whole(@"(?:אני |כבר |עדיין )*לא שומע(?:ת|ים)?(?: (?:אותך|כלום|שום דבר|אותך בכלל|אותך טוב|את הקול|את הקול שלך))?|לא שומעים (?:אותך|כלום)(?: בכלל)?|למה (?:אתה )?(?:לא מדבר|שותק|בשקט|לא עונה בקול)(?: איתי| אליי| אלי)?|איפה הקול(?: שלך)?|(?:תחזיר|תדליק|תפעיל|הפעל|החזר|תפתח)(?: לי)? את הקול(?: שלך)?(?: חזרה| בחזרה)?|(?:תדבר|דבר|תמשיך לדבר|תחזור לדבר|תתחיל לדבר)(?: איתי| אתי| אליי| אלי| בקול| שוב| רגיל| בקול רם)+|תדבר|תחזור לדבר|(?:עם|תחזור עם|תענה עם) קול|בקול(?: רם)?|(?:תענה|תגיב|תקריא|תגיד)(?: לי)? בקול(?: רם)?|(?:אני )?(?:רוצה|יכול) לשמוע אותך|תן לשמוע אותך|תשמיע קול|unmute|speak|talk to me|i cant hear you");
  static Regex Whole(string any) => new("^(?:" + any + ")$", Plain);

  /// Turn the voice on (true), off (false), or neither (null). Only when the whole sentence says so.
  public static bool? Voice(string s) {
    if (s.Length > 60) return null;
    var w = Words(AfterWake(s) is { Length: > 0 } after ? after : s); if (w.Count == 0) return null;
    var whole = string.Join(" ", w);
    while (w.Count > 1 && Lead.Contains(w[0])) w.RemoveAt(0);
    while (w.Count > 1 && Trail.Contains(w[w.Count - 1])) w.RemoveAt(w.Count - 1);
    var t = string.Join(" ", w);
    return On.IsMatch(t) || On.IsMatch(whole) ? true : Off.IsMatch(t) || Off.IsMatch(whole) ? false : null;
  }
}

/// How loud the room is, block after block, and since when it is quiet. The floor follows the room: down at once, up slowly.
sealed class Level {
  double floor = double.NaN; int run; bool on; readonly Queue<double> last = new();
  public double Quiet { get; private set; } = 60;
  public double Loud { get; private set; }
  public bool Sound => Quiet == 0;
  public void Add(double db, double seconds) {
    db = Math.Max(-96, db);
    if (double.IsNaN(floor)) floor = Math.Min(-45, Math.Max(-88, db));
    // Easier to stay than to begin: the end of a word is softer than its start.
    var over = db > Math.Max(floor + (on ? 5 : 9), on ? -70 : -66);
    run = over ? run + 1 : 0;
    // One loud block is a key or a click; two in a row may be a voice.
    if (run >= 2) { Quiet = 0; on = true; } else { Quiet += seconds; if (Quiet > .2) on = false; }
    floor = db < floor ? floor + (db - floor) * .3 : floor + (over ? 1 : 3) * seconds;
    // A voice goes up and down all the time. Whatever stays the same for a second is the room: a fan, a hum, a microphone that woke up.
    last.Enqueue(db); if (last.Count > 33) { last.Dequeue(); if (over && last.Max() - last.Min() < 4) { floor = last.Average(); on = false; run = 0; Quiet = Math.Max(Quiet, 1); } }
    floor = Math.Min(-30, Math.Max(-88, floor));
    var now = Math.Min(1, Math.Max(0, (db - floor - 6) / 30));
    Loud += (now - Loud) * (now > Loud ? .6 : .2);
  }
}

/// Listens to the words as they come: wakes on the name, hands over whole sentences, and lets go when the talk is over.
/// `Heard` gets everything since the last `Cut`; the one who listens starts from nothing after it.
sealed class Listener {
  public bool Awake { get; private set; }
  public bool Busy { get; private set; }
  public bool Speaking { get; private set; }
  public bool Silent;                       // the voice is off: "quiet" can then only mean "stop"
  public double Linger = 7;
  public Action Called = () => { }, Stop = () => { }, Hush = () => { }, Bye = () => { }, Released = () => { }, Cut = () => { };
  public Action<string> Live = _ => { }, Said = _ => { };
  public Action<bool> Voice = _ => { };

  string text = "", shown = ""; double changed, active, ended = -60; bool talk;
  readonly List<string> own = new();

  /// Opens without the name: a key, a click.
  public void Open(double now) { Drop(); Awake = talk = true; active = now; }
  public void Close() { Drop(); Awake = talk = false; }
  public void Working(bool on, double now) {
    if (Busy == on) return; Busy = on;
    // Something came back: there may be an answer to it, without the name.
    if (!on && talk) { Awake = true; active = now; }
  }
  public void Talking(bool on, double now) {
    if (Speaking == on) return; Speaking = on;
    if (on) return;
    ended = now; if (talk) { Awake = true; active = now; }
  }
  /// A sentence of ours that goes to the loudspeaker. The microphone hears it too.
  public void Own(string sentence) { own.AddRange(Spoken.Words(sentence)); if (own.Count > 90) own.RemoveRange(0, own.Count - 90); }

  bool Mine(string w) => own.Any(o => o == w || w.Length > 3 && o.Length > 3 && (o.StartsWith(w.Substring(0, 4), StringComparison.Ordinal) || o.EndsWith(w.Substring(w.Length - 4), StringComparison.Ordinal)));
  /// The sentence without what the loudspeaker said into it.
  string Fresh(string s, double now) {
    if (own.Count == 0 || !Speaking && now - ended > 1.5 && changed - ended > 1.5) return s;
    var parts = s.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries); var from = 0; int same = 0, all = 0;
    foreach (var p in parts) foreach (var w in Spoken.Words(p)) { all++; if (Mine(w)) same++; }
    if (all == 0) return "";
    if (same >= all * .6 && !Spoken.IsStop(parts[parts.Length - 1])) return "";
    while (from < parts.Length && Spoken.Words(parts[from]).All(Mine)) from++;
    return string.Join(" ", parts.Skip(from));
  }
  string Turn(double now) { var t = Spoken.AfterWake(text) ?? text; return Fresh(t.Trim(), now); }
  void Drop() { text = shown = ""; Cut(); }

  public void Heard(string all, double now) {
    all = all.Trim(); if (all == text) return;
    text = all; changed = now;
    if (Busy || Speaking) {
      var said = Turn(now); var last = Spoken.Words(said).LastOrDefault() ?? "";
      if (Spoken.IsStop(said) && !Spoken.MayGoOn(said) || Speaking && last != "" && !Mine(last) && Spoken.IsStop(last) && !Spoken.MayGoOn(last)) { Halted(now); return; }
      if (Speaking && Spoken.Words(said).Count(w => !Mine(w)) >= 2) { Speaking = false; ended = now; Hush(); }
    }
    if (!Awake) {
      if (Spoken.AfterWake(text) == null) return;
      Awake = talk = true; Called();
    }
    var turn = Turn(now);
    if (turn != "") { active = now; if (turn != shown) { shown = turn; Live(turn); } }
    else if (Spoken.AfterWake(text) == "") active = now;
  }
  void Halted(double now) { Drop(); Speaking = false; ended = now; if (talk) { Awake = true; active = now; } Stop(); }

  /// `quiet` = seconds without a sound, `settled` = every sound so far has already become words.
  public void Tick(double now, double quiet, bool settled) {
    var still = now - changed;
    if ((Busy || Speaking) && text != "" && settled && quiet > .4) { var said = Turn(now); if (Spoken.IsStop(said) && Spoken.Voice(said) == null) { Halted(now); return; } }
    if (!Awake) { if (text != "" && (quiet > 1.4 && settled && still > .8 || text.Length > 300)) Drop(); return; }
    var turn = Turn(now);
    if (turn == "") {
      if (text != "" && settled && quiet > .5) Drop();
      if (Speaking || now - active < Linger || !settled && now - active < Linger + 2.5) return;
      Drop(); Awake = false;
      // Still at work: only the ear closes. The talk goes on when the work is done.
      if (!Busy) { talk = false; Released(); }
      return;
    }
    var pause = Spoken.Pause(turn);
    if (!(quiet >= pause && (settled || still >= Math.Min(.35, pause)) || still >= 2.4)) return;
    Drop(); active = now;
    if (Spoken.IsBye(turn)) { Awake = talk = false; Bye(); return; }
    if (Spoken.Voice(turn) is bool on && !(!on && Silent)) { Voice(on); return; }
    if (Spoken.IsStop(turn) || Spoken.Voice(turn) == false) { Stop(); return; }
    Said(turn);
  }
}
