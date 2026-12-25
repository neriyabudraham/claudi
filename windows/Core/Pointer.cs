// Pointer: whether Claudi moves the mouse. One choice of the user, kept with the other settings, and changed in the menu or by saying it.
using System.Collections.Generic;
using System.Text.RegularExpressions;

namespace Claudi;

public enum Mice { Smart, Show, Never }

public static class Pointer {
  public static readonly IReadOnlyList<Mice> All = [Mice.Smart, Mice.Show, Mice.Never];
  public static Mice Of(string s) => s switch { "show" => Mice.Show, "never" => Mice.Never, _ => Mice.Smart };
  public static Mice Of(Store s) => Of(s.Text("pointer", ""));
  public static string Id(Mice m) => m switch { Mice.Show => "show", Mice.Never => "never", _ => "smart" };
  public static void Set(Store s, Mice m) => s.Set("pointer", Id(m));

  // ---- what the user reads and hears
  public static string Title(Mice m) => m switch { Mice.Show => "תמיד עם העכבר, מול העיניים", Mice.Never => "בלי להזיז את העכבר", _ => "עם העכבר, כשצריך" };
  public static string Why(Mice m) => m switch {
    Mice.Show => "כל מה שאפשר לעשות על המסך נעשה שם, ורואים כל צעד. קצת יותר איטי.",
    Mice.Never => "העכבר נשאר במקום. קלודי לוחץ על כפתורים ישירות ומקליד, ואומר אם משהו דורש עכבר.",
    _ => "מה שאפשר לעשות ישירות נעשה ישירות, וזה הכי מהיר. כשאין דרך כזאת, או כשמבקשים לראות, קלודי מזיז את העכבר, לוחץ ומקליד.",
  };
  public static string Said(Mice m) => m switch {
    Mice.Show => "מעכשיו אני עובד עם העכבר והמקלדת, ורואים כל צעד.",
    Mice.Never => "מעכשיו העכבר נשאר במקום. לחיצות אעשה בלי להזיז אותו.",
    _ => "מעכשיו אשתמש בעכבר רק כשאין דרך ישירה.",
  };

  // ---- what Claude reads
  public static string Rule(Mice m) => m switch {
    Mice.Show => "The user chose to see the work (setting \"עכבר ומקלדת\": תמיד עם העכבר). Whatever can be done on the screen is done there with `act`, with the mouse and the keyboard in front of them, also when a hidden way is quicker. `shell` is only for what has no screen.",
    Mice.Never => "The user chose to work without moving the mouse (setting \"עכבר ומקלדת\": בלי להזיז את העכבר). `act` presses controls directly and the pointer stays in its place; `move` and `drag` do not work, and neither does pressing a place that is not a control. Then use `key` or `shell`; when nothing but the mouse can do it, say so in one sentence and that saying \"תשתמש בעכבר\" allows it.",
    _ => "The user lets you use the mouse and the keyboard whenever they are needed; you never ask permission for it, and never say that you cannot. When they ask for it (\"עם העכבר\", \"תלחץ בעצמך\", \"תראה לי\") do that whole task visibly with `act`, also when there is a quicker way.",
  };

  // ---- a sentence that is only about this. Anything longer is a task, and goes to Claude.
  const string Lead = "^(?:(?:טוב|אוקיי|אוקי|אז|בבקשה|מעכשיו|מהיום|עכשיו|תמיד|קלודי|please|from now on|always) )*(?:אני (?:רוצה|מבקש|מבקשת|מעדיף|מעדיפה) )?", Trail = "(?: (?:בבקשה|מעכשיו|מהיום|עכשיו|תמיד|קלודי|תודה|please|from now on|always))*$";
  const string Use = "(?:ש?תשתמש|ש?תעבוד|ש?תפעיל|תשתלט|ש?תשתלט|השתמש|תעבדי|תשתמשי|ש?תעשה (?:את )?(?:הכל|הכול))(?: (?:אתה|בעצמך|לבד|לי))*", Mouse = "(?:בעכבר|עם (?:ה)?עכבר|את העכבר|על העכבר)(?: (?:שלי|בעצמך|לבד|והמקלדת|ובמקלדת|ומקלדת))*";
  const string Need = "(?:(?:רק|only) )?(?:כשצריך|כשצריכים|אם צריך|כשאין ברירה|אם אין ברירה|כשחייבים|כשחייב|לפי הצורך|when needed|if needed|when you need it|when you need to)";
  static readonly Regex
    Smart = new(Lead + "(?:(?:" + Use + " )?" + Mouse + "|עכבר|use the mouse|(?:the )?mouse) " + Need + Trail, RegexOptions.CultureInvariant),
    Show = new(Lead + "(?:" + Use + " " + Mouse + "|use the mouse(?: yourself)?|work with the mouse)" + Trail, RegexOptions.CultureInvariant),
    Never = new(Lead + "(?:(?:ש?לא|אל) (?:תיגע|תגע|תזיז|תשתמש|תעבוד|תפעיל)(?: לי)? " + Mouse + "|(?:" + Use + " )?בלי (?:ה)?עכבר|(?:" + Use + " )?בלי (?:לגעת|להזיז|להשתמש) " + Mouse + "|תפסיק (?:לגעת|להזיז|להשתמש)(?: לי)? " + Mouse + "|תעזוב(?: לי)? את העכבר(?: שלי)?|(?:do not|dont|don t|never|stop) (?:touch|touching|move|moving|use|using) (?:the|my) mouse|(?:work )?without the mouse)" + Trail, RegexOptions.CultureInvariant);
  public static Mice? Asked(string s) {
    if (s.Contains("?")) return null; var w = string.Join(" ", Spoken.Words(Spoken.AfterWake(s) is { Length: > 0 } rest ? rest : s));
    return Smart.IsMatch(w) ? Mice.Smart : Never.IsMatch(w) ? Mice.Never : Show.IsMatch(w) ? Mice.Show : null;
  }
}
