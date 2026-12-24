// Stage: what is seen of the work. The brain speaks on its own thread; everything here is on the thread of the windows.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Claudi;

public sealed class Stage : IDisposable {
  public readonly Agent Agent; public readonly Hands Hands = new(); public readonly Ball Ball; public readonly Card Card; public readonly Hotkey Keys; readonly Tray tray; readonly Dispatcher ui = Dispatcher.CurrentDispatcher; readonly Store store;
  string waiting = ""; bool busy, acting, setting; DispatcherTimer? calm; readonly DispatcherTimer rest;
  public bool Busy => busy;
  const string Auto = @"Software\Microsoft\Windows\CurrentVersion\Run";
  static readonly (string Id, string Name)[] Models = [("claude-opus-5-6", "Opus 5.6, הכי חכם"), ("claude-sonnet-5-6", "Sonnet 5.6, מאוזן"), ("claude-haiku-5-5", "Haiku 5.5, הכי מהיר")];

  public Stage(string folder) {
    Agent = new(folder, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), Version(), Hands); store = Agent.Store;
    Ball = new(store); Card = new(Ball, Look.Font(folder)); Ball.Show(); Win.Mine = [Ball.Handle, Card.Handle];
    rest = new() { Interval = TimeSpan.FromMinutes(3) }; rest.Tick += (_, _) => { rest.Stop(); if (!busy && !Card.IsVisible) Ball.Body.Mood = Mood.Asleep; };
    tray = new(Open) { Items = Menu }; Keys = new(Press);
    Ball.Pressed += () => { if (Card.Writing) Card.Close(true); else Open(); }; Ball.Menu += tray.Open;
    Card.Said += Say; Card.Halt += Halt;
    Agent.Text += s => On(() => { Card.Answer(s); if (!acting && busy) Ball.Body.Mood = Mood.Speaking; });
    Agent.Doing += n => On(() => { Card.Status(Doing(n), true); Ball.Body.Mood = Mood.Thinking; });
    Agent.Busy += b => On(() => { busy = b; if (b) { Card.Status("חושב…", true); Ball.Body.Mood = Mood.Thinking; } else Quiet(); });
    Agent.Trouble += s => On(() => { if (busy) { Card.Status(s, true); return; } Card.Answer(s); Ball.Body.Mood = Mood.Trouble; Calm(); if (Agent.Brain.Fault == Reason.Out) SignIn(); });
    Agent.Missing += () => On(() => { setting = false; Install(); }); Agent.Released += () => On(() => { Card.Close(true); Ball.Body.Mood = Mood.Asleep; });
    Agent.Runs.Changed += () => On(() => { if (!busy) Quiet(); });
    Hands.Using += on => ui.Invoke(() => { acting = on; Ball.Pass(on); Card.Pass(on); if (busy) Ball.Body.Mood = on ? Mood.Acting : Mood.Thinking; });
    Hands.Calm = Body.Calm; Ball.Body.Mood = Mood.Ready;
  }
  void On(Action f) => ui.BeginInvoke(f);
  public void Start() { Agent.Start(); if (store.Yes("met")) return; store.Set("met", true); Card.Asked(""); Card.Answer("היי, אני קלודי. כותבים לי מה צריך, ואני עושה את זה במחשב. פותחים אותי בלחיצה עליי" + (Keys.Name.Length > 0 ? " או ב-\u2066" + Keys.Name + "\u2069" : "") + "."); }

  // ---- the user
  public void Open() { rest.Stop(); if (!busy && Ball.Body.Mood != Mood.Trouble) Ball.Body.Mood = Mood.Listening; Card.Write(); }
  void Press() { if (busy) Halt(); else if (Card.Writing) Card.Close(true); else Open(); }
  public void Say(string s) { waiting = s; if (!busy) Card.Asked(s); Agent.Ask(s); }
  public void Halt() { Agent.Stop(); Card.Status("עוצר…", true); }
  void Quiet() {
    var on = Agent.Runs.Going; Card.Status(on.Count == 0 ? "" : "עובד ברקע: " + (on.Count == 1 ? on[0] : on.Count + " פעולות"), false);
    if (Ball.Body.Mood != Mood.Trouble) Ball.Body.Mood = on.Count > 0 ? Mood.Thinking : Mood.Ready; rest.Stop(); rest.Start();
  }
  void Calm() { calm?.Stop(); calm = new() { Interval = TimeSpan.FromSeconds(6) }; calm.Tick += (_, _) => { calm.Stop(); if (!busy && Ball.Body.Mood == Mood.Trouble) Ball.Body.Mood = Mood.Ready; }; calm.Start(); }
  static string Doing(string tool) => tool.Split(["__"], StringSplitOptions.None).Last() switch {
    "act" => "עובד על המסך…", "look" => "קורא את החלון…", "shell" => "מריץ פקודה…", "remember" => "שומר לזיכרון…", "release" => "מסיים…", "WebSearch" => "מחפש ברשת…", "WebFetch" => "קורא דף ברשת…", _ => "עובד…",
  };

  // ---- Claude Code and its account
  void Install() {
    if (setting) return; Card.Answer("כדי לעבוד אני צריך את Claude Code, התוכנה של Anthropic שדרכה אני מתחבר לחשבון Claude. ההתקנה לא דורשת סיסמת מנהל.");
    Card.Offer(("להתקין את Claude Code", true, () => During("מתקין את Claude Code…", Setup.Install, async () => { if (await Setup.In()) Again(); else SignIn(); }, Install)), ("לא עכשיו", false, Later));
  }
  void SignIn() {
    if (setting) return; Card.Answer("צריך להיכנס לחשבון Claude. הדף של Anthropic ייפתח בדפדפן, ואחרי האישור אני ממשיך מכאן.");
    Card.Offer(("להיכנס לחשבון Claude", true, () => During("מחכה לכניסה בדפדפן…", Setup.Login, () => { Again(); return System.Threading.Tasks.Task.CompletedTask; }, SignIn)), ("לא עכשיו", false, Later));
  }
  void Later() { Card.Offer(); Card.Close(true); Ball.Body.Mood = Mood.Ready; }
  async void During(string words, Func<System.Threading.Tasks.Task<string?>> work, Func<System.Threading.Tasks.Task> then, Action retry) {
    if (setting) return; setting = true; Card.Offer(); Card.Status(words, true); Ball.Body.Mood = Mood.Thinking; string? wrong;
    try { wrong = await work(); } catch (Exception e) { Log.Write("setup: " + e.Message); wrong = "זה לא הצליח. אפשר לנסות שוב."; }
    setting = false; Card.Status("", false); Ball.Body.Mood = Mood.Ready; if (wrong == null) { await then(); return; } retry(); Card.Answer(wrong);
  }
  /// <summary>The request that waited for the installation or the account goes on by itself.</summary>
  void Again() { Agent.Redial(); if (waiting.Length > 0) { Card.Asked(waiting); Agent.Ask(waiting); } else Card.Answer("מחובר. אפשר לכתוב לי מה צריך."); }

  // ---- the menu
  IEnumerable<Tray.Item> Menu() {
    yield return new("לכתוב לקלודי" + (Keys.Name.Length > 0 ? " (\u2066" + Keys.Name + "\u2069)" : ""), Open);
    if (busy) yield return new("לעצור", Halt);
    yield return new("שיחה חדשה", () => { waiting = ""; Agent.Renew(); Card.Close(true); }); yield return new("-");
    var now = store.Text("model", Models[0].Id); yield return new("מודל", null, false, Models.Select(m => new Tray.Item(m.Name, () => { store.Set("model", m.Id); Agent.Redial(); }, m.Id == now)));
    if (Brain.Installed() == null) yield return new("להתקין את Claude Code", () => { Open(); Install(); }); else yield return new("להיכנס לחשבון Claude", () => { Open(); SignIn(); });
    yield return new("להפעיל עם Windows", () => Boot(!Boots), Boots); yield return new("-");
    yield return new("קלודי, גרסה \u2066" + About.Version + "\u2069"); yield return new("יציאה", () => Application.Current.Shutdown());
  }
  public IReadOnlyList<string> Words => Menu().Select(x => x.Text).ToList();
  public void ShowMenu() => tray.Open();
  static bool Boots { get { using var k = Registry.CurrentUser.OpenSubKey(Auto); return k?.GetValue("Claudi") is string s && s.IndexOf(Exe, StringComparison.OrdinalIgnoreCase) >= 0; } }
  static void Boot(bool on) { using var k = Registry.CurrentUser.CreateSubKey(Auto); if (on) k.SetValue("Claudi", "\"" + Exe + "\" --quiet"); else k.DeleteValue("Claudi", false); }
  static string Exe => Process.GetCurrentProcess().MainModule!.FileName;
  static string Version() { using var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"); var b = k?.GetValue("CurrentBuildNumber") as string ?? ""; int.TryParse(b, out var n); return (n >= 22000 ? "Windows 11" : "Windows 10") + " (build " + b + ")"; }
  public void Dispose() { Keys.Dispose(); tray.Dispose(); Agent.Dispose(); }
}
