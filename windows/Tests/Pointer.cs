// The mouse: which sentences choose how it is used, what stays an ordinary request, and what Claude is told.
using System;
using System.Linq;
using System.IO;

namespace Claudi;

static partial class Tests {
  static void Mouse(string home) {
    void Are(Mice? m, params string[] all) { foreach (var s in all) Is(Pointer.Asked(s) == m, "about the mouse, " + (m?.ToString() ?? "a request") + ": " + s); }
    Are(Mice.Show, "תשתמש בעכבר", "תשתמש אתה בעכבר", "קלודי, תשתמש בעצמך בעכבר", "היי קלודי תשתמש בעכבר בעצמך", "תעבוד עם העכבר", "תשתלט על העכבר", "אני רוצה שתשתמש בעכבר", "תעשה הכל עם העכבר", "מעכשיו תעבוד עם העכבר והמקלדת", "use the mouse", "Please use the mouse yourself.");
    Are(Mice.Never, "אל תיגע בעכבר", "אל תיגע לי בעכבר שלי", "אל תזיז את העכבר", "לא תזיז את העכבר", "אל תשתמש בעכבר", "תעבוד בלי העכבר", "תעבוד בלי עכבר", "בלי העכבר בבקשה", "תפסיק להזיז את העכבר", "תפסיק להזיז לי את העכבר", "תעזוב את העכבר", "תעבוד בלי להזיז את העכבר", "don't move the mouse", "do not use my mouse", "work without the mouse");
    Are(Mice.Smart, "תשתמש בעכבר רק כשצריך", "תשתמש בעכבר כשאין ברירה", "תעבוד עם העכבר לפי הצורך", "עכבר רק כשצריך", "use the mouse only when needed");
    Are(null, "אתה יכול להשתמש בעכבר", "אתה יכול להשתמש בעכבר?", "תשתמש בעכבר?", "תזיז את העכבר", "תזיז את העכבר ימינה", "תעבוד ברקע", "תשתמש בעכבר ותפתח את כרום", "תקנה לי עכבר", "תחפש עכבר בלי חוט", "תשלח לדנה שתשתמש בעכבר", "", "קלודי");
    foreach (var x in new[] { "תפתח את ההגדרות של קלודי", "תפתח את ההגדרות שלך", "היי קלודי, תפתח את ההגדרות שלך", "איפה ההגדרות שלך?", "הגדרות של קלודי", "תפתח לי בבקשה את ההגדרות שלך", "open your settings", "open Claudi's settings" }) Is(Spoken.IsSettings(x), "its own settings: " + x);
    foreach (var x in new[] { "תפתח הגדרות", "תפתח את ההגדרות של ווטסאפ", "תפתח את ההגדרות של המחשב", "תשנה את ההגדרות שלך כך שתדבר מהר", "open settings", "הגדרות" }) Is(!Spoken.IsSettings(x), "a request about other settings: " + x);
    foreach (var m in Pointer.All) Is(Pointer.Why(m).Length > 20, "explained: " + m);
    var k = new Store(Path.Combine(home, "drop")); k.Remember("לענות קצר", true, "", ""); k.Remember("לענות קצר ובעברית", true, "", ""); k.Remember("לענות קצר", false, "", "");
    Is(k.Drop(true, "לענות קצר") && k.Lines(true).Single() == "לענות קצר ובעברית" && k.Lines(false).Count == 1, "one line goes, and only it"); Is(!k.Drop(true, "אין כזאת"), "a line that is not there");
    var s = new Store(Path.Combine(home, "pointer")); Is(Pointer.Of(s) == Mice.Smart, "the mouse is used when needed, unless something else was chosen");
    foreach (var m in Pointer.All) { Pointer.Set(s, m); Is(Pointer.Of(new Store(s.Folder)) == m, "the choice lasts: " + m); var p = Prompt.System(s, "10", DateTime.Now); Is(p.Contains(Pointer.Rule(m)) && Pointer.All.Count(x => p.Contains(Pointer.Rule(x))) == 1, "Claude is told: " + m); }
  }
}
