// The stage, about its own version: tells once that there is a new one, updates when asked, or by itself when the user chose that and nothing is going on.
using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;

namespace Claudi;

public sealed partial class Stage {
#if TRIAL
  const int Each = 1, Day = 4, Hour = 2, Rest = 5;
#else
  const int Each = 60, Day = 20 * 3600, Hour = 3600, Rest = 600;
#endif
  /// <summary>The program closed so that this one takes its place. The file already waits beside it.</summary>
  public News? Next { get; private set; }
  readonly Update update = new(About.Build); News? news; bool looking, wish; DispatcherTimer? watch;
  const string Cut = "עצרתי. הגרסה לא השתנתה.", Unknown = "לא הצלחתי לבדוק עכשיו אם יש גרסה חדשה. אפשר לנסות שוב בעוד רגע.";
  static double Now => DateTimeOffset.UtcNow.ToUnixTimeSeconds();
  static string N(string version) => "\u2066" + version + "\u2069";
  bool Works => busy || setting || Agent.Going.Count > 0 || Agent.Guest?.Busy == true || Agent.House.Fetching || bringing != null;
  /// Nobody is in the middle of anything with Claudi.
  /// A question that stands on the screen untouched is not work: it is asked again the next time Claudi is opened.
  bool Free => !Works && (!Card.IsVisible || Card.Rested(Rest)) && !Sound.IsOpen && !Sound.Talks;

  void Watch() {
    if (!Home.Renews) return; Home.Register(); watch = new() { Interval = TimeSpan.FromSeconds(Each) };
    watch.Tick += (_, _) => {
      if (Next != null || looking) return; if (wish) { if (!Works) Go(); return; }
      if (store.Yes("daily", true) && Math.Abs(Now - store.Number("looked", 0)) > Day) { Seek(false); return; }
      if (news == null || !Free) return;
      if (store.Yes("alone")) { if (store.Number("bad", 0) != news.Build) Slip(); }
      else if (store.Number("told", 0) != news.Build) { store.Set("told", news.Build); Card.Asked(""); Card.Answer("יש לי גרסה חדשה, " + N(news.Version) + ". אפשר " + (Sound.Hears ? "להגיד" : "לכתוב") + " ״תעדכן את עצמך״, או ללחוץ על הסמל שלי ליד השעון."); }
    };
    watch.Start();
  }
  void Tell(string s) { Card.Answer(s); Sound.Say(s); Card.Leave(); }
  bool Fixed() { if (Home.Renews) return false; Tell(About.Build == 0 ? "העותק הזה נבנה מהקוד, ולכן הוא לא מתעדכן לבד." : "העותק הזה לא הותקן במחשב, ולכן הוא לא מתעדכן לבד. אפשר להוריד את הגרסה החדשה מהאתר."); return true; }

  /// <summary>Is there a new one. When the user asked there is always an answer.</summary>
  async void Seek(bool asked) {
    if (asked && Fixed() || looking) return; looking = true; var known = true; if (asked) Card.Status("בודק אם יש גרסה חדשה…", true);
    try { news = await update.Look(); store.Set("looked", Now); } catch (Exception e) { Log.Write("update: " + e.Message); known = false; store.Set("looked", Now - Day + Hour); }
    looking = false; if (!asked) return; if (busy) Card.Status("חושב…", true); else Card.Status("", false);
    if (!known) Tell(Unknown); else if (news == null) Tell("זאת הגרסה האחרונה, " + N(About.Version) + ".");
    else { store.Set("told", news.Build); Card.Answer("יש גרסה חדשה, " + N(news.Version) + "."); Sound.Say("יש גרסה חדשה, " + news.Version + "."); Card.Offer(("לעדכן", true, Go), ("לא עכשיו", false, Later)); }
  }
  /// <summary>The user asked for it: now, or right when the work ends.</summary>
  void Go() {
    if (Fixed()) return; if (Works) { if (wish || setting) return; wish = true; watch!.Interval = TimeSpan.FromSeconds(1); Tell("אתעדכן מיד בסוף העבודה."); return; }
    wish = false; watch!.Interval = TimeSpan.FromSeconds(Each);
    During("בודק אם יש גרסה חדשה…", async stop => {
      try { news = await update.Look(stop); } catch (Exception e) { Log.Write("update: " + e.Message); return stop.IsCancellationRequested ? Cut : Unknown; }
      if (news == null) return null; Card.Status("מתעדכן לגרסה " + N(news.Version) + "…", true); return await Bring(news, stop);
    }, async () => {
      if (news == null) { Tell("זאת הגרסה האחרונה, " + N(About.Version) + "."); return; }
      if (Works) { Go(); return; } // something started meanwhile
      var s = "מתעדכן לגרסה " + N(news.Version) + ". חוזר בעוד רגע."; Card.Answer(s); Sound.Say(s); for (var i = 0; i < 40 && (i < 6 || Sound.Talks); i++) await Task.Delay(200); store.Set("asked", true); Leave(news);
    }, () => Card.Offer(("לנסות שוב", true, Go), ("לא עכשיו", false, Later)));
  }
  /// By itself: no window and no word until the new one is up.
  async void Slip() {
    looking = true; var n = news!; var wrong = await Bring(n, CancellationToken.None); looking = false;
    if (wrong != null) { news = null; Log.Write("update: not taken"); } else if (Free) Leave(n);
  }
  async Task<string?> Bring(News n, CancellationToken stop) {
    var to = Swap.New(Home.Exe); var wrong = await update.Fetch(n, to, _ => { }, stop); if (wrong != null) return wrong;
    if (Home.BuildOf(to) == n.Build) return null; Log.Write("update: the file is of build " + Home.BuildOf(to) + ", not " + n.Build); return "הקובץ שהגיע לא זהה לזה שפרסמנו, ולכן הוא לא הותקן.";
  }
  void Leave(News n) { store.Set("what", n.What); Next = n; Application.Current.Shutdown(); }

  /// <summary>The first words of a version that just took the place of another, or of the one that came back.</summary>
  public void Arrived(bool back) {
    var asked = store.Yes("asked"); store.Set("asked", false); var what = store.Text("what"); store.Set("what", ""); _ = Task.Run(async () => { for (var i = 0; i < 60 && !Swap.Tidy(Home.Exe); i++) await Task.Delay(500); });
    var s = back ? "העדכון לא הצליח, ולכן נשארתי בגרסה " + N(About.Version) + "." : "עודכנתי לגרסה " + N(About.Version) + "." + (what.Length > 0 ? "\n" + what : "");
    if (busy) return; Card.Asked(""); Card.Answer(s); if (asked) Sound.Say(s); Card.Leave();
  }
  IEnumerable<Tray.Item> Versions() {
    if (!Home.Renews) yield break; bool daily = store.Yes("daily", true), alone = store.Yes("alone");
    if (news != null) yield return new("לעדכן לגרסה " + news.Version, () => { Open(); Go(); });
    yield return new("עדכונים", null, false, [new("לבדוק עכשיו", () => { Open(); Seek(true); }), new("לבדוק פעם ביום", () => store.Set("daily", !daily), daily), new("להתעדכן לבד כשאין עבודה פתוחה", () => store.Set("alone", !alone), alone)]);
  }
}
