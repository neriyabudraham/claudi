// Mind: the card of the settings that says who thinks for Claudi. Claude Code with a paid account, a model that runs on this computer, or the Claude app with any account, also a free one.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace Claudi;

public sealed partial class Stage {
  sealed partial class Options {
    static string Gb(double n) => "\u2066" + n.ToString("0.#", CultureInfo.InvariantCulture) + "\u2069 ג״ב";
    static void Seen(UIElement e, bool on) { var v = on ? Visibility.Visible : Visibility.Collapsed; if (e.Visibility != v) e.Visibility = v; }
    static void Said(Button b, string s) { if (b.Content as string != s) b.Content = s; }
    void Turned(string kind) {
      var was = at.store.Text("brain", "cli"); if (was != kind) { if (kind == "cli") at.tried = false; else at.Leave(); if (kind != "app") at.Quit(); if (at.Card.Buttons.Count > 0) { at.Card.Offer(); at.Card.Close(true); } }
      at.store.Set("brain", kind); at.Agent.Redial(); if (kind == "local") _ = at.Agent.House.Look(); if (kind == "app") at.Missed(true);
    }

    StackPanel account = null!;
    void Thinks() {
      var b = Block("מי חושב", "קלודי הוא הקול והידיים. מאחוריו חושב קלוד, או מודל אחר לבחירתך."); string Now() => at.store.Text("brain") is "local" or "app" ? at.store.Text("brain") : "cli";
      b.Children.Add(Choice("mind", "חשבון Claude בתשלום", "החזק והמהיר ביותר. עובד דרך Claude Code, בתוכנית Pro או Max.", () => Now() == "cli", () => Turned("cli")));
      b.Children.Add(Choice("mind", "האפליקציה של Claude, גם בחשבון חינמי", "כותבים בקלוד, והוא עובד במחשב עם הידיים של קלודי.", () => Now() == "app", () => Turned("app")));
      b.Children.Add(Choice("mind", "מודל במחשב הזה", "בלי חשבון ובלי תשלום. עם Ollama או LM Studio.", () => Now() == "local", () => Turned("local")));
      StackPanel app = null!, home = null!; fresh.Add(() => { Seen(app, Now() == "app"); Seen(home, Now() == "local"); Seen(Frame(account), Now() == "cli"); });          // before what they show, so that nothing is looked for that nobody chose
      app = Application(); home = Homely(); foreach (var p in new[] { app, home }) { p.Margin = new(0, 12, 0, 0); b.Children.Add(p); }
    }

    /// <summary>How far a download got.</summary>
    static (Border Bar, Border Part) Bar() { var part = new Border { CornerRadius = new(4), Background = Look.Coral, HorizontalAlignment = HorizontalAlignment.Left, Width = 0 }; return (new Border { Height = 8, CornerRadius = new(4), Background = Look.Edge, Margin = new(0, 10, 0, 2), Child = part }, part); }

    // ---- the Claude app
    StackPanel Application() {
      var p = new StackPanel(); var text = Words("", 15.5, Look.Ink); p.Children.Add(text); var stand = AppBrain.Stand.Missing; DateTime asked = default; var closing = false;
      var (bar, part) = Bar(); p.Children.Add(bar);
      Button main = null!; main = Look.Button("", true, async () => {
        switch (stand) {
          case AppBrain.Stand.Missing: at.Bring(); break;
          case AppBrain.Stand.Coming: at.Quit(); break;
          case AppBrain.Stand.Off: at.Join(true); break;
          case AppBrain.Stand.Restart: closing = true; Put(text, "סוגרים ופותחים את Claude…"); at.Reopen(); await Task.Delay(4000); closing = false; break;
          case AppBrain.Stand.Spoilt: foreach (var f in at.Claude.Files.Where(System.IO.File.Exists)) { try { Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + f + "\"") { UseShellExecute = false })?.Dispose(); } catch (System.ComponentModel.Win32Exception e) { Log.Write("claude app: " + e.Message); } break; } break;
        }
        asked = default; Fresh();
      });
      var other = Look.Button("", false, () => { if (stand == AppBrain.Stand.Missing) { at.Web("https://claude.com/download"); return; } if (stand == AppBrain.Stand.Ready || stand == AppBrain.Stand.Restart) at.Join(false); asked = default; Fresh(); }); p.Children.Add(Row(main, other));
      var how = Words("כותבים שם כרגיל, למשל ״תפתח לי ספוטיפיי״. מה שאומרים לקלודי עובר לשם בשיחה חדשה, ונשאר ללחוץ על שליחה. התשובה מופיעה שם ולא בבועה.", 14, Look.Dim); how.Margin = new(0, 10, 0, 6); p.Children.Add(how);
      var safe = Words("Claude מבקש אישור לכל כלי, ואפשר לבחור שם ״לאשר תמיד״. לפני שליחה, תשלום או מחיקה קלודי שואל בחלון נפרד. בחשבון חינמי יש מגבלת שימוש של Anthropic.", 14, Look.Dim); p.Children.Add(safe);
      fresh.Add(() => {
        if (p.Visibility != Visibility.Visible || closing) return; if ((DateTime.UtcNow - asked).TotalSeconds >= 3) { asked = DateTime.UtcNow; stand = at.Agent.App.Look(); }
        if (at.bringing != null) stand = AppBrain.Stand.Coming; else if (stand == AppBrain.Stand.Coming) { asked = DateTime.UtcNow; stand = at.Agent.App.Look(); }
        Seen(bar, stand == AppBrain.Stand.Coming && !at.placing); part.Width = Math.Max(0, Math.Min(1, at.part)) * bar.ActualWidth;
        Put(text, stand switch {
          AppBrain.Stand.Missing => at.sad ?? "קלוד חושב באפליקציה הרשמית של Anthropic, עם החשבון שלך, וקלודי נותן לו ידיים במחשב. היא עוד לא מותקנת כאן.",
          AppBrain.Stand.Coming => at.placing ? "מתקינים את האפליקציה של Claude…" : "מורידים את האפליקציה של Claude, " + N((int)(at.part * 100) + "%") + ". אפשר להמשיך לעבוד בינתיים.",
          AppBrain.Stand.Off => "קלוד חושב באפליקציה שלו, עם החשבון שלך, וקלודי נותן לו ידיים במחשב. נשאר לחבר ביניהם.",
          AppBrain.Stand.Restart => "קלודי נוסף לאפליקציה. כדי שהיא תראה אותו צריך לסגור ולפתוח אותה פעם אחת.",
          AppBrain.Stand.Ready => "מחובר לאפליקציה של Claude.", _ => "קובץ ההגדרות של Claude לא נקרא, ולכן קלודי לא נגע בו." });
        Said(main, stand switch { AppBrain.Stand.Missing => at.sad != null ? "ניסיון נוסף" : "התקנת האפליקציה של Claude", AppBrain.Stand.Coming => "ביטול", AppBrain.Stand.Off => "חיבור לאפליקציה של Claude", AppBrain.Stand.Restart => "סגירה ופתיחה של Claude", _ => "הצגת הקובץ" }); Seen(main, stand != AppBrain.Stand.Ready && !(stand == AppBrain.Stand.Coming && at.placing));
        Said(other, stand == AppBrain.Stand.Missing ? "הורדה מהאתר" : stand == AppBrain.Stand.Spoilt ? "בדיקה חוזרת" : "ניתוק"); Seen(other, stand is AppBrain.Stand.Missing or AppBrain.Stand.Ready or AppBrain.Stand.Restart or AppBrain.Stand.Spoilt); Seen(how, stand == AppBrain.Stand.Ready); Seen(safe, stand == AppBrain.Stand.Ready);
      });
      return p;
    }

    // ---- a model on this computer
    StackPanel Homely() {
      var h = at.Agent.House; var p = new StackPanel(); var text = Words("", 15.5, Look.Ink); p.Children.Add(text); var opening = DateTime.MinValue; DateTime asked = default; var memory = LocalHouse.Memory();
      var list = new StackPanel { Margin = new(0, 6, 0, 0) }; p.Children.Add(list); var shown = "\0"; var inside = new List<Action>();
      var (bar, part) = Bar(); p.Children.Add(bar);
      Button main = null!; main = Look.Button("", true, () => {
        if (h.Fetching) h.Quit(); else if (h.Now == LocalHouse.Stand.None) { if (LocalHouse.Installed) { opening = DateTime.UtcNow; _ = Task.Run(async () => { h.Open(); await Task.Delay(3000); await h.Look(); at.On(() => { opening = default; at.Agent.Redial(); Fresh(); }); }); } else at.Web("https://ollama.com/download"); }
        else _ = h.Fetch(LocalAdvice.Name, LocalAdvice.Gb); Fresh();
      });
      var other = Look.Button("או LM Studio", false, () => at.Web("https://lmstudio.ai/download")); p.Children.Add(Row(main, other)); var why = Words("", 14, Look.Dim); why.Margin = new(0, 10, 0, 0); p.Children.Add(why);
      fresh.Add(() => {
        if (p.Visibility != Visibility.Visible) return; if (!h.Still && !h.Fetching && (DateTime.UtcNow - asked).TotalSeconds >= (h.Now == LocalHouse.Stand.Ready ? 30 : 5)) { asked = DateTime.UtcNow; _ = h.Look(); }
        var able = h.Able; var pick = h.Pick; var pull = h.Pull; var pulling = pull is { Word: null }; var fits = LocalAdvice.Fits(memory); var ready = h.Now == LocalHouse.Stand.Ready && pick != null;
        // the models that can work, when there is more than one to choose from
        var ids = ready && able.Count > 1 ? string.Join("\n", able.Select(x => x.Id)) : ""; if (ids != shown) {
          shown = ids; foreach (var f in inside) fresh.Remove(f); inside.Clear(); list.Children.Clear();
          if (ids.Length > 0) foreach (var x in able) { var had = fresh.Count; var c = Choice("house", x.Model.Title, (h.Servers.Count > 1 ? x.Server.Title : "") + (x.Model.Away ? (h.Servers.Count > 1 ? ", " : "") + "רץ בענן" : ""), () => h.Pick?.Id == x.Id, () => { at.store.Set("localModel", x.Id); at.Agent.Redial(); }); inside.Add(fresh[had]); list.Children.Add(c); inside[inside.Count - 1](); }
        }
        Seen(list, ids.Length > 0); var started = (DateTime.UtcNow - opening).TotalSeconds < 12;
        Put(text, pulling ? "מורידים את \u2066" + pull!.Name + "\u2069" + (pull.Part is { } n ? ", " + N((int)(n * 100) + "%") : "") : started ? "פותחים את Ollama…" : h.Now switch {
          LocalHouse.Stand.Looking => "מחפשים מודל במחשב…", LocalHouse.Stand.None => "קלודי יכול לחשוב עם מודל שרץ במחשב שלך. מה שאומרים לו לא נשלח לשום שרת.",
          LocalHouse.Stand.Empty => h.Picks.Count == 0 ? (h.Servers.FirstOrDefault()?.Title ?? "השרת") + " פתוח, ואין בו עדיין מודל." : "המודלים שמותקנים כאן לא יודעים להפעיל כלים, ולכן לא יוכלו לעבוד במחשב.",
          _ => pick == null ? "אין כאן מודל שמתאים." : at.Agent.Note is { Length: > 0 } note ? note : able.Count == 1 ? "\u2066" + pick.Model.Title + "\u2069 ב-" + pick.Server.Title + "." : "המודלים שיכולים לעבוד במחשב:" });
        Seen(bar, pulling && pull!.Part != null); if (pull?.Part is { } q) part.Width = Math.Max(0, Math.Min(1, q)) * bar.ActualWidth;
        var has = h.Picks.Any(x => x.Model.Name.StartsWith(LocalAdvice.Name, StringComparison.Ordinal)); var offer = h.Ollama != null && fits && !has && h.Now is (LocalHouse.Stand.Empty or LocalHouse.Stand.Ready); var none = h.Now == LocalHouse.Stand.None;
        Said(main, pulling ? "ביטול" : none ? LocalHouse.Installed ? "פתיחת Ollama" : "הורדת Ollama" : pull?.Word != null ? "ניסיון נוסף" : "הורדת " + LocalAdvice.Name); Seen(main, pulling || none || offer); main.IsEnabled = !started; Seen(other, none && !LocalHouse.Installed && !pulling);
        Put(why, pulling ? "אפשר להמשיך לעבוד בינתיים." : pull?.Word is { } wrong ? wrong : none ? "Ollama היא תוכנה חינמית שמריצה מודלים. מתקינים, פותחים, וקלודי מוצא אותה לבד. ב-LM Studio מפעילים את השרת בלשונית Developer."
          : h.Now == LocalHouse.Stand.Looking ? "" : !ready ? h.Ollama == null ? "מורידים מודל שתומך בכלים (tools) מתוך התוכנה, וקלודי ימצא אותו." : fits ? "זה המודל שמתאים לזיכרון של המחשב הזה, " + Gb(LocalAdvice.Gb) + "." : "במחשב הזה יש " + Gb(Math.Round(memory / 1073741824.0)) + " זיכרון. מודל שיודע גם לעבוד במחשב צריך 16 לפחות, ולכן כאן עדיף חיבור אחר."
          : (pick!.Model.Away ? "המודל הזה רץ בשרתים של " + pick.Server.Title + ", לא במחשב שלך. מה שאומרים לו יוצא לשם."
            : !pick.Server.Here ? "השרת הזה לא ברשת שלך. מה שאומרים לקלודי יוצא אליו." : pick.Heavy(memory) ? "המודל הזה גדול לזיכרון של המחשב, והתשובות יהיו איטיות."
            : "מה שאומרים לקלודי נשאר אצלך, גם בלי אינטרנט. מודל מקומי איטי מקלוד ומבין פחות, במיוחד בעברית ובמשימות ארוכות, ובלי עוזרים ברקע.") + (offer ? " מומלץ למחשב הזה: \u2066" + LocalAdvice.Name + "\u2069, " + Gb(LocalAdvice.Gb) + "." : ""));
        Seen(why, why.Text.Length > 0);
      });
      p.Children.Add(Elsewhere(h)); return p;
    }
    /// <summary>A server at another address: another computer at home, or any that speaks like OpenAI.</summary>
    StackPanel Elsewhere(LocalHouse h) {
      var p = new StackPanel { Margin = new(0, 12, 0, 0) }; var inner = new StackPanel { Visibility = h.Typed.Length > 0 ? Visibility.Visible : Visibility.Collapsed, Margin = new(0, 10, 0, 0) };
      Button open = null!; open = Look.Button("שרת בכתובת אחרת", false, () => { inner.Visibility = inner.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible; }); open.HorizontalAlignment = HorizontalAlignment.Left; p.Children.Add(open);
      inner.Children.Add(Words("כתובת השרת", 14, Look.Dim, 4)); var address = Line("כתובת השרת", true); address.Text = h.Typed; inner.Children.Add(address); var label = Words("", 14, Look.Dim, 4); label.Margin = new(0, 8, 0, 4); inner.Children.Add(label);
      var key = new PasswordBox { Padding = new(12, 10, 12, 10), MinHeight = 44, FontSize = 15.5, FlowDirection = FlowDirection.LeftToRight }; AutomationProperties.SetName(key, "מפתח של השרת"); inner.Children.Add(key);
      inner.Children.Add(Row(Look.Button("שמירה וחיבור", true, () => { var to = address.Text.Trim(); at.store.Set("localURL", to); if (key.Password.Length > 0) at.hub.Keys.Set("local-model", key.Password); else if (to.Length == 0) at.hub.Keys.Set("local-model", ""); key.Password = ""; h.Now = LocalHouse.Stand.Looking; _ = h.Look(); at.Agent.Redial(); Fresh(); })));
      var why = Words("מתאים לכל שרת שמדבר כמו OpenAI, למשל llama.cpp או vLLM. ריק: המחשב הזה.", 14, Look.Dim); why.Margin = new(0, 8, 0, 0); inner.Children.Add(why); p.Children.Add(inner);
      fresh.Add(() => { if (p.IsVisible) Put(label, h.Key.Length > 0 ? "המפתח שמור. אפשר להחליף" : "מפתח, אם השרת דורש"); }); return p;
    }
  }
}
