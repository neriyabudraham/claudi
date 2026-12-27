// Stage: what is seen of the work. The brain speaks on its own thread; everything here is on the thread of the windows.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Net.NetworkInformation;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Claudi;

public sealed partial class Stage : IDisposable {
  public readonly Agent Agent; public readonly Hands Hands = new(); public readonly Ball Ball; public readonly Card Card; public readonly Hotkey Keys; public readonly Sound Sound; readonly Tray tray; readonly Dispatcher ui = Dispatcher.CurrentDispatcher; readonly Store store;
  string waiting = ""; bool busy, acting, setting, turned; CancellationTokenSource? job; string doing = "", hello = ""; bool tried, left, account, awaits; DispatcherTimer? calm; readonly DispatcherTimer rest;
  public bool Busy => busy;
  /// <summary>What is missing is installed without asking first. The checks turn it on only where they look at it.</summary>
  internal bool Alone;
  const string Auto = @"Software\Microsoft\Windows\CurrentVersion\Run";
  static readonly (string Id, string Name)[] Models = [("claude-opus-5-6", "Opus 5.6, הכי חכם"), ("claude-sonnet-5-6", "Sonnet 5.6, מאוזן"), ("claude-haiku-5-5", "Haiku 5.5, הכי מהיר")];

  public Stage(string folder, System.Net.Http.HttpMessageHandler? by = null) {
    Alone = by == null; var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile); Agent = new(folder, home, Version(), Hands, Services(folder)); Agent.Tools.Pages = new(new Browser(Hands.Visit), () => Pointer.Of(store)); store = Agent.Store; Claude = new(store); Equip(home);
    Sound = new(store, folder); Ball = new(store); Card = new(Ball, Look.Font(folder)); Ball.Show(); Win.Mine = [Ball.Handle, Card.Handle];
    rest = new() { Interval = TimeSpan.FromMinutes(3) }; rest.Tick += (_, _) => { rest.Stop(); if (!busy && !Card.IsVisible) Ball.Body.Mood = Mood.Asleep; };
    tray = new(Open) { Items = Menu }; Keys = new(Press);
    Ball.Pressed += () => { if (Card.Writing) Card.Close(true); else Open(); }; Ball.Menu += tray.Open;
    Card.Said += Say; Card.Halt += Halt; Card.Typing += Sound.Close; Card.Gone += () => { Card.Hold = false; if (!busy) Sound.Close(); };
    Agent.Crew.Changed += () => On(() => { if (!busy) Quiet(); }); Agent.Told += (t, s) => On(() => { answers.Enqueue((t, s)); Tell(); });
    Agent.Text += s => On(() => { main = s; Card.Answer(s); Sound.Answer(s); if (!acting && busy) Ball.Body.Mood = Mood.Speaking; });
    Agent.Doing += n => On(() => { Sound.Pause(); Card.Status(Doing(n), true); Ball.Body.Mood = Mood.Thinking; });
    Agent.Busy += b => On(() => { busy = b; Sound.Working(b); if (b) { main = ""; Card.Status("חושב…", true); Ball.Body.Mood = Mood.Thinking; } else { Quiet(); Tell(); } });
    Agent.Trouble += s => On(() => { if (busy) { Card.Status(s, true); return; } Card.Answer(s); Sound.Say(s); Ball.Body.Mood = Mood.Trouble; Calm(); if (Agent.Mind == Agent.Brain && Agent.Brain.Fault == Reason.Out) SignIn(); });
    Agent.Noted += () => On(() => { if (busy && main.Length == 0 && Agent.Note is { Length: > 0 } n) Card.Status(n, true); options?.Fresh(); });
    Agent.House.Fetched += () => On(() => { if (store.Text("brain") == "local") Agent.Redial(); options?.Fresh(); });
    Agent.Missing += () => On(Lack); Agent.Released += () => On(() => { Card.Close(true); Ball.Body.Mood = Mood.Asleep; });
    Agent.Runs.Changed += () => On(() => { if (!busy) Quiet(); });
    Hands.Using += on => ui.Invoke(() => { acting = on; Ball.Pass(on); Card.Pass(on); if (busy) Ball.Body.Mood = on ? Mood.Acting : Mood.Thinking; });
    Sound.Called += () => { rest.Stop(); Agent.Near(); if (busy) return; if (Card.Buttons.Count == 0) Card.Asked(""); Hark(); };
    Sound.Opened += on => { Card.Hold = on; if (busy) return; if (on) { rest.Stop(); if (!Sound.Talks) Hark(); return; } Ball.Body.Voice = 0; if (Ball.Body.Mood == Mood.Listening) Ball.Body.Mood = Mood.Ready; Quiet(); Card.Leave(); };
    Sound.Live += s => Card.Live(s, !busy); Sound.Said += s => { Card.Written(); Say(s); }; Sound.Stop += () => { if (busy) Halt(); }; Sound.Voice += Voice;
    Sound.Bye += () => { Card.Written(); Card.Asked(""); Card.Answer("סגור."); Sound.Say("סגור."); }; Sound.Changed += Ears;
    Sound.Loud += v => Ball.Body.Voice = Ball.Body.Mood is Mood.Listening or Mood.Speaking ? v : 0;
    Sound.Talking += on => { if (!on) Ball.Body.Voice = 0; if (!acting && Ball.Body.Mood != Mood.Trouble) Ball.Body.Mood = on ? Mood.Speaking : busy ? Mood.Thinking : Sound.IsOpen ? Mood.Listening : Mood.Ready; if (!on) Tell(); };
    Hands.Chosen = () => Pointer.Of(store); Hands.Calm = Body.Calm; Ball.Body.Mood = Mood.Ready; Belong(folder, by); if (by == null) Hosting();
  }
  void On(Action f) => ui.BeginInvoke(f); internal void Options_Fresh() => options?.Fresh();
  public void Start() { Agent.Start(); hub.Warm(); Sound.Start(); Watch(); Meet(); Missed(); if (store.Yes("met")) return; store.Set("met", true); Card.Asked(""); Card.Answer(hello = "היי, אני קלודי. כותבים לי מה צריך, ואני עושה את זה במחשב. פותחים אותי בלחיצה עליי" + (Keys.Name.Length > 0 ? " או ב-\u2066" + Keys.Name + "\u2069" : "") + "."); }

  // ---- the user
  public void Open() { rest.Stop(); Agent.Near(); Meet(); Sound.Open(); if (Offered) Hear(false); if (!busy && Ball.Body.Mood != Mood.Trouble) Ball.Body.Mood = Mood.Listening; Card.Write(); }
  void Press() { if (busy) Halt(); else if (Card.Writing) Card.Close(true); else Open(); }
  public void Say(string s) {
    // "Be quiet", "stop" and "update yourself" are for Claudi itself, also when they are written.
    if (Spoken.Voice(s) is bool on) { Voice(on); return; } if (Spoken.IsStop(s)) { if (busy) Halt(); else if (Agent.Going.Count > 0) Cease(); else Card.Leave(); return; }
    var own = Update.Asked(s); if (own != Update.Word.None) { if (!busy) Card.Asked(s); if (own == Update.Word.Go) Go(); else Seek(true); return; }
    if (Spoken.IsSettings(s)) { if (!busy) Card.Close(true); Settings(); return; }
    // About the mouse: kept from now on. In the middle of a task Claude hears it too, since it is about the task.
    if (Pointer.Asked(s) is { } m) { Pointer.Set(store, m); if (!busy) { Card.Asked(s); Card.Answer(Pointer.Said(m)); Sound.Say(Pointer.Said(m)); Card.Leave(); return; } }
    waiting = s; if (!busy) Card.Asked(s); Agent.Ask(s);
  }
  public void Halt() { if (setting) { job?.Cancel(); return; } Agent.Stop(); Card.Status("עוצר…", true); }
  void Cease() { Agent.Rest(); Card.Status("עצרתי את מה שרץ ברקע.", false); }
  // Answers of helpers wait for the end of what is being done and said now, and come under it.
  readonly Queue<(string Title, string Text)> answers = new(); string main = "";
  void Tell() {
    if (busy || Sound.Talks || answers.Count == 0) return; var (t, s) = answers.Dequeue(); main = (main.Length > 0 ? main + "\n\n" : "") + t + ":\n" + s;
    Card.Answer(main); Sound.Bring(t + ". " + s); Quiet(); if (answers.Count > 0 && !Sound.Talks) On(Tell);
  }
  void Quiet() {
    if (job != null) { Card.Status(doing, true); return; } var on = Agent.Going; Card.Status(on.Count == 0 ? "" : "עובד ברקע: " + (on.Count == 1 ? on[0] : on.Count + " פעולות"), false);
    if (Ball.Body.Mood != Mood.Trouble && !Sound.Talks) Ball.Body.Mood = on.Count > 0 ? Mood.Thinking : Mood.Ready; if (Sound.IsOpen && on.Count == 0 && !Sound.Talks) Hark(); rest.Stop(); rest.Start();
  }
  void Hark() { Card.Status("מקשיב…", false); if (Ball.Body.Mood != Mood.Trouble) Ball.Body.Mood = Mood.Listening; }
  void Calm() { calm?.Stop(); calm = new() { Interval = TimeSpan.FromSeconds(6) }; calm.Tick += (_, _) => { calm.Stop(); if (!busy && Ball.Body.Mood == Mood.Trouble) Ball.Body.Mood = Mood.Ready; }; calm.Start(); }
  static string Doing(string tool) => tool.Split(["__"], StringSplitOptions.None).Last() switch {
    "act" => "עובד על המסך…", "page" => "עובד בתוך הדף…", "look" => "קורא את החלון…", "shell" => "מריץ פקודה…", "remember" => "שומר לזיכרון…", "release" => "מסיים…", "use" => "עובד ברקע…", "tools" => "מחפש כלי…", "delegate" => "מעביר לעבודה ברקע…", "WebSearch" => "מחפש ברשת…", "WebFetch" => "קורא דף ברשת…", _ => "עובד…",
  };

  // ---- Claude Code and its account
  /// <summary>Claude Code thinks and is not on the computer. It is installed right away, once in a run; after a stop or a failure there is a button.</summary>
  void Lack() {
    if (job != null) { Card.Status(doing, true); return; } setting = false; if (!Alone || tried || !Cli) { Install(); return; }
    var first = hello.Length > 0 ? hello + "\n\n" : ""; hello = "";
    if (!NetworkInterface.GetIsNetworkAvailable()) {
      Card.Answer(first + "כדי לחשוב אני צריך את Claude Code, התוכנה של Anthropic. אין עכשיו חיבור לאינטרנט, ואתקין אותה כשהוא יחזור."); Card.Offer(("לנסות עכשיו", true, () => { awaits = false; Place(); }), ("לא עכשיו", false, Later)); awaits = true;
      void Back(object? _, NetworkAvailabilityEventArgs e) { if (!e.IsAvailable) return; NetworkChange.NetworkAvailabilityChanged -= Back; On(() => { if (awaits && Cli && !setting && Brain.Installed() == null) { awaits = false; Place(); } }); }
      NetworkChange.NetworkAvailabilityChanged += Back; return;
    }
    tried = true; Card.Answer(first + "אני חושב בעזרת Claude Code, התוכנה של Anthropic. היא לא הייתה במחשב הזה, ולכן אני מתקין אותה עכשיו."); Place();
  }
  void Place() { tried = true; During("מתקין את Claude Code…", Setup.Install, async () => { var known = await Setup.In(); if (!Cli) return; if (known) Again(); else SignIn(); }, Install, true); }
  void Install() {
    if (setting || !Cli) return; Card.Answer("כדי לעבוד אני צריך את Claude Code, התוכנה של Anthropic שדרכה אני מתחבר לחשבון Claude. ההתקנה לא דורשת סיסמת מנהל.");
    Card.Offer(("להתקין את Claude Code", true, Place), ("לא עכשיו", false, Later));
  }
  void SignIn() {
    if (setting) return; Card.Answer("צריך להיכנס לחשבון Claude. הדף של Anthropic ייפתח בדפדפן, ואחרי האישור אני ממשיך מכאן.");
    Card.Offer(("להיכנס לחשבון Claude", true, () => During("מחכה לכניסה בדפדפן…", Setup.Login, () => { if (Cli) Again(); return Task.CompletedTask; }, SignIn, true)), ("לא עכשיו", false, Later));
  }
  /// <summary>Someone else thinks from now on: what was being done for Claude Code is not needed.</summary>
  void Leave() { awaits = false; if (job == null || !account) return; left = true; job.Cancel(); }
  void Later() { awaits = false; Card.Offer(); Card.Close(true); Ball.Body.Mood = Mood.Ready; }
  async void During(string words, Func<CancellationToken, Task<string?>> work, Func<Task> then, Action retry, bool its = false) {
    if (setting) return; setting = true; doing = words; account = its; Card.Offer(); Card.Status(words, true); Ball.Body.Mood = Mood.Thinking; string? wrong;
    job = new(); try { wrong = await work(job.Token); } catch (Exception e) { Log.Write("setup: " + e.Message); wrong = "זה לא הצליח. אפשר לנסות שוב."; }
    job.Dispose(); job = null; setting = false; Card.Status("", false); Ball.Body.Mood = Mood.Ready;
    if (left) { left = false; Card.Offer(); Card.Close(true); if (Cli && Brain.Installed() == null) Lack(); return; } if (wrong == null) { await then(); return; } retry(); Card.Answer(wrong);
  }
  /// <summary>The request that waited for the installation or the account goes on by itself.</summary>
  void Again() { Agent.Redial(); if (waiting.Length > 0) { Card.Asked(waiting); Agent.Ask(waiting); } else Card.Answer("מחובר. אפשר לכתוב לי מה צריך."); }

  // ---- hearing and speaking
  /// <summary>Offered once, when everything else is in place and the user has opened Claudi.</summary>
  bool Offered => Sound.Can && !store.Yes("ear") && !store.Yes("hear") && !busy && !setting && Card.Buttons.Count == 0 && (!Cli || Brain.Installed() != null);
  /// <summary>Claude Code thinks, and not a local model or the Claude app.</summary>
  bool Cli => store.Text("brain") is not ("local" or "app");
  internal void Hear(bool asked) {
    if (setting) return; store.Set("ear", true); turned = true; if (Sound.Parts.Ready) { Sound.Listen(true); return; }
    Card.Answer((asked ? "" : "אפשר גם לדבר איתי: אומרים ״היי קלודי״ ומבקשים. ") + "השמיעה היא הורדה אחת של " + Math.Round(Parts.Megabytes(Parts.Kind)) + " מ״ב. היא עובדת במחשב עצמו, והקול לא יוצא ממנו. בזמן ההקשבה Windows מציג סימן של מיקרופון ליד השעון.");
    Card.Offer(("להפעיל שמיעה", true, Fetch), ("לא עכשיו", false, Later));
  }
  void Fetch() => During("מוריד את השמיעה…", stop => Sound.Parts.Get(new Steps(n => On(() => { if (setting) Card.Status(doing = "מוריד את השמיעה, " + n + "%", true); })).At, stop), () => { Sound.Listen(true); return Task.CompletedTask; }, () => { Card.Answer(""); Card.Offer(("להמשיך את ההורדה", true, Fetch), ("לא עכשיו", false, Later)); });
  /// <summary>Tells each whole percent once.</summary>
  sealed class Steps(Action<int> tell) { int last = -1; public void At(double far) { var n = (int)(far * 100); if (n != last) { last = n; tell(n); } } }
  /// <summary>Told only to someone who has just turned the hearing on; later on it is in the menu.</summary>
  void Ears(Ear now) {
    if (!turned || busy || now is Ear.Off or Ear.Opening) return; turned = now is Ear.NoMicrophone or Ear.Blocked;
    if (now == Ear.On) { Card.Offer(); Card.Answer("אני מקשיב. אומרים ״היי קלודי״ ומבקשים."); }
    else if (now == Ear.Blocked) { Card.Answer("Windows חוסם את המיקרופון. בהגדרות שלו צריך להדליק את הגישה למיקרופון, וגם את השורה של אפליקציות שולחן העבודה."); Card.Offer(("לפתוח את ההגדרות", true, () => { Card.Offer(); Microphone(); }), ("לא עכשיו", false, Later)); }
    else Card.Answer(now == Ear.NoMicrophone ? "לא מצאתי מיקרופון. כשיתחבר אחד, אתחיל להקשיב לבד." : "השמיעה לא הצליחה לעלות במחשב הזה. אפשר להמשיך לכתוב לי.");
  }
  static void Microphone() { try { Process.Start(new ProcessStartInfo("ms-settings:privacy-microphone") { UseShellExecute = true })?.Dispose(); } catch (Exception e) { Log.Write("settings: " + e.Message); } }
  async void Voice(bool on) {
    if (on && !await Task.Run(() => Mouth.Has())) {
      if (busy || setting) { Card.Status("אין במחשב קול בעברית.", busy); return; } Card.Asked(""); Card.Answer("אין במחשב קול בעברית. Windows יכול להוסיף אחד בחינם, והוא יבקש לזה אישור של מנהל המחשב.");
      Card.Offer(("להוסיף קול בעברית", true, () => During("מוסיף קול בעברית…", Setup.Voice, () => { Voice(true); return Task.CompletedTask; }, () => Voice(true))), ("לא עכשיו", false, Later)); return;
    }
    Sound.Speaks = on; if (!busy) Card.Asked(""); Card.Answer(on ? "מעכשיו אני גם מדבר." : "שותק, מעכשיו רק בכתב."); Sound.Say("מעכשיו אני גם מדבר."); if (!busy) Card.Leave();
  }

  // ---- the menu
  IEnumerable<Tray.Item> Menu() {
    yield return new("לכתוב לקלודי", Open) { Key = Keys.Name };
    if (busy) yield return new("לעצור", Halt); else if (Agent.Going.Count > 0) yield return new("לעצור את מה שרץ ברקע", Cease);
    yield return new("שיחה חדשה", () => { waiting = ""; Agent.Renew(); Card.Close(true); }); yield return new("-");
    if (Sound.Can) yield return !Sound.Parts.Ready ? new("להפעיל שמיעה", () => { Open(); Hear(true); }) : new("להקשיב ל״היי קלודי״", () => { if (Sound.Hears) Sound.Listen(false); else Hear(true); }, Sound.Hears);
    if (Sound.Hears && Sound.State == Ear.Blocked) yield return new("המיקרופון חסום, לפתוח את ההגדרות", Microphone); if (Sound.Hears && Sound.State == Ear.NoMicrophone) yield return new("אין מיקרופון מחובר");
    yield return new("לענות בקול", () => { Open(); Voice(!Sound.Speaks); }, Sound.Speaks); yield return new("-");
    var mouse = Pointer.Of(store); yield return new("עכבר ומקלדת", null, false, Pointer.All.Select(m => new Tray.Item(Pointer.Title(m), () => { Pointer.Set(store, m); Card.Asked(""); Card.Answer(Pointer.Said(m)); Card.Leave(); }, m == mouse)).Concat([new("-"), new("הדגמה: להזיז עכשיו את העכבר", () => _ = Hands.Wave())]));
    if (Cli) { var now = store.Text("model", Models[0].Id); yield return new("מודל", null, false, Models.Select(m => new Tray.Item(m.Name, () => { store.Set("model", m.Id); Agent.Redial(); }, m.Id == now))); }
    if (!Cli) yield return new("מי חושב", Settings); else if (Brain.Installed() == null) yield return new("להתקין את Claude Code", () => { Open(); Install(); }); else yield return new("להיכנס לחשבון Claude", () => { Open(); SignIn(); });
    yield return new("להפעיל עם Windows", () => Boot(!Boots), Boots); yield return new("הגדרות", Settings); yield return new("-");
    foreach (var x in Versions()) yield return x;
    yield return new("קלודי, גרסה " + About.Version); yield return new("יציאה", () => Application.Current.Shutdown());
  }
  public IReadOnlyList<string> Words => Menu().Select(x => x.Text).ToList();
  public void ShowMenu() => tray.Open();
  static bool Boots { get { using var k = Registry.CurrentUser.OpenSubKey(Auto); return k?.GetValue("Claudi") is string s && s.IndexOf(Exe, StringComparison.OrdinalIgnoreCase) >= 0; } }
  static void Boot(bool on) { using var k = Registry.CurrentUser.CreateSubKey(Auto); if (on) k.SetValue("Claudi", "\"" + Exe + "\" --quiet"); else k.DeleteValue("Claudi", false); }
  static string Exe => Home.Me;
  static string Version() { using var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"); var b = k?.GetValue("CurrentBuildNumber") as string ?? ""; int.TryParse(b, out var n); return (n >= 22000 ? "Windows 11" : "Windows 10") + " (build " + b + ")"; }
  public void Dispose() { Log.Write("closing"); watch?.Stop(); round?.Stop(); Keys.Dispose(); tray.Dispose(); Sound.Dispose(); Agent.Dispose(); me.Dispose(); }
}
