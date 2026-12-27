// Checks: who thinks for Claudi. The card in the settings in all its states, the settings file of the Claude app in folders made for this, and the window that asks before a risky step.
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace Claudi;

sealed partial class Checks {
  async Task Who() {
    var s = stage.Agent.Store; var h = stage.Agent.House; var app = stage.Claude; var to = ""; var browse = stage.Browse; stage.Browse = u => to = u; h.Still = true; h.Now = LocalHouse.Stand.None;
    var place = Path.Combine(folder, "claude-app"); app.Roaming = Path.Combine(place, "Roaming"); app.Local = Path.Combine(place, "Local"); Directory.CreateDirectory(app.Roaming); Directory.CreateDirectory(app.Local); DateTime? since = null; app.Since = () => since; stage.Agent.App.Look = app.Look;
    stage.Settings(); await Task.Delay(500); var w = stage.Panel!; var scroll = Every<ScrollViewer>(w).First();
    string Named(DependencyObject o) => AutomationProperties.GetName(o) is { Length: > 0 } x ? x : (o as ContentControl)?.Content as string ?? ""; bool Has(string x) => Every<TextBlock>(w).Any(t => t.IsVisible && t.Text.Contains(x)); Button? Of(string x) => Every<Button>(w).FirstOrDefault(b => b.IsVisible && Named(b) == x);
    async Task<bool> Press(string x) { if (!await Until(() => Of(x) is { IsEnabled: true }, 5)) return false; var b = Of(x)!; b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, b)); await Task.Delay(200); return true; }
    async Task Look(string name) { await Task.Delay(1300); w.UpdateLayout(); Shot("who-" + name); var tall = Every<Button>(w).Where(b => b.IsVisible && b.ActualHeight < 44).Select(Named).ToList(); if (tall.Count > 0) Is("big enough to press in " + name, false, string.Join(", ", tall)); if (Every<Control>(w).Any(c => c.IsVisible && c is (Button or RadioButton or TextBox or PasswordBox) && Named(c).Length == 0)) Is("everything has a name in " + name, false); }
    void Choose(int i) { var r = Every<RadioButton>(w)[i]; r.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, r)); }

    var three = Every<RadioButton>(w).Take(3).ToList(); Is("who thinks is first, and it is Claude Code", three.Count == 3 && Named(three[0]).StartsWith("חשבון Claude בתשלום") && three[0].IsChecked == true && Has("חשבון Claude"), string.Join("|", three.Select(Named))); await Look("cli");

    // a model on this computer: nothing is really asked here
    Choose(2); Is("a model on this computer is chosen at once", s.Text("brain") == "local" && await Until(() => stage.Agent.Mind == stage.Agent.Local, 4)); Is("and it says how to get one", await Until(() => Has("שרץ במחשב שלך") && Of("או LM Studio") != null, 4)); await Look("none");
    Is("the way to Ollama", await Press("הורדת Ollama") && to == "https://ollama.com/download", to);
    var os = new LocalServer(LocalKind.Ollama, "http://127.0.0.1:11434"); var fits = LocalAdvice.Fits(LocalHouse.Memory()); h.Servers = [os]; h.Picks = []; h.Now = LocalHouse.Stand.Empty; stage.Options_Fresh(); Is("a server with no model", Has("אין בו עדיין מודל") && (Of("הורדת " + LocalAdvice.Name) != null) == fits, "fits " + fits); await Look("empty");
    h.Pull = new(LocalAdvice.Name, 0.42); stage.Options_Fresh(); Is("how far the download got", Has("42%") && Of("ביטול") != null); await Look("pull"); h.Pull = new(LocalAdvice.Name, null, "ההורדה נעצרה באמצע. ניסיון נוסף ממשיך מאותו מקום."); stage.Options_Fresh(); Is("a download that stopped", Has("נעצרה באמצע")); await Look("failed"); h.Pull = null;
    LocalPick M(string n, double gb) => new(os, new(n, n, (long)(gb * 1e9))); h.Picks = [M("gemma4:e4b", 1)]; h.Now = LocalHouse.Stand.Ready; stage.Options_Fresh(); Is("one model, ready", Has("gemma4:e4b") && Has("נשאר אצלך")); await Look("ready");
    h.Picks = [M("gemma4:e4b", 1), M("qwen3.5:9b", 2)]; stage.Options_Fresh(); await Task.Delay(300); var pair = Every<RadioButton>(w).Where(r => Named(r).StartsWith("gemma4") || Named(r).StartsWith("qwen3")).ToList(); Is("two models to choose from, and one is marked", pair.Count == 2 && pair.Count(r => r.IsChecked == true) == 1, pair.Count + "");
    if (pair.Count == 2) { var other = pair.First(r => r.IsChecked != true); other.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, other)); await Task.Delay(200); Is("the other one is chosen", other.IsChecked == true && s.Text("localModel").EndsWith(Named(other).Split(',')[0], StringComparison.Ordinal), s.Text("localModel")); } await Look("two");
    Is("a place for another address", await Press("שרת בכתובת אחרת") && Every<TextBox>(w).Any(b => b.IsVisible && Named(b) == "כתובת השרת") && Every<PasswordBox>(w).Any(b => b.IsVisible)); scroll.ScrollToVerticalOffset(220); await Look("address"); scroll.ScrollToTop();

    // the Claude app
    Choose(1); Is("the Claude app is chosen", await Until(() => stage.Agent.Mind == stage.Agent.App, 4) && await Until(() => Of("התקנת האפליקציה של Claude") != null && Of("הורדה מהאתר") != null, 5)); await Look("app-missing");
    stage.bringing = new(); stage.part = 0.37; Is("how far the Claude app got", await Until(() => Has("37%") && Of("ביטול") != null, 4) && stage.Agent.App.Look() != AppBrain.Stand.Ready); await Look("app-coming"); stage.placing = true; Is("being installed, it cannot be stopped", await Until(() => Has("מתקינים את האפליקציה") && Of("ביטול") == null, 4)); await Look("app-placing"); stage.placing = false; stage.bringing.Dispose(); stage.bringing = null;
    stage.sad = "ההורדה נקטעה. כדאי לבדוק את החיבור לאינטרנט ולנסות שוב."; Is("a download that failed can be tried again", await Until(() => Has("נקטעה") && Of("ניסיון נוסף") != null, 4)); await Look("app-failed"); stage.sad = null; Is("a file of someone else is refused", !Maker.Anthropic(Home.Me) && !Maker.Anthropic(System.IO.Path.Combine(Environment.SystemDirectory, "notepad.exe")) && Maker.Its("CN=\"Anthropic, PBC\", O=\"Anthropic, PBC\", L=San Francisco, S=California, C=US") && !Maker.Its("CN=\"Anthropic, PBC\", O=Someone, C=US"));
    var package = Path.Combine(app.Local, "Packages", "Claude_checks", "LocalCache", "Roaming", "Claude"); Directory.CreateDirectory(package); var file = Path.Combine(package, "claude_desktop_config.json"); const string mine = "{\"mcpServers\":{\"files\":{\"command\":\"npx\",\"args\":[\"-y\"]}},\"theme\":\"dark\"}"; File.WriteAllText(file, mine); since = DateTime.UtcNow.AddMinutes(-5);
    Is("found, and not joined yet", await Until(() => Of("חיבור לאפליקציה של Claude") != null, 6)); await Look("app-off");
    Is("joining writes in every place it may read", await Press("חיבור לאפליקציה של Claude") && app.Files.Count == 2 && app.Files.All(f => HandsFile.Command(File.ReadAllText(f)) == app.Me), string.Join("|", app.Files)); var now = File.ReadAllText(file); Is("and keeps what was there", now.Contains("npx") && now.Contains("dark") && File.ReadAllText(Path.Combine(package, "claude_desktop_config.before-claudi.json")) == mine, now);
    Is("an open Claude has to be opened again", app.Look() == AppBrain.Stand.Restart && await Until(() => Of("סגירה ופתיחה של Claude") != null, 6)); await Look("app-restart"); since = DateTime.UtcNow.AddSeconds(1); app.Came(); Is("then it is ready", app.Look() == AppBrain.Stand.Ready && await Until(() => Has("מחובר לאפליקציה של Claude"), 6)); await Look("app-ready");
    to = ""; stage.Agent.App.Open = u => { to = u; return true; }; stage.Say("תפתח לי את המחשבון"); Is("what is said goes to a new chat there", await Until(() => to.StartsWith("claude://claude.ai/new?q=", StringComparison.Ordinal), 5) && Uri.UnescapeDataString(to).Contains("תפתח לי את המחשבון"), to); await Task.Delay(700); Shot("who-app-sent"); stage.Card.Close(true);
    var was = app.Me; app.Me = @"C:\Elsewhere\Claudi.exe"; app.Follow(); Is("the entry follows Claudi to a new place", app.Files.All(f => HandsFile.Command(File.ReadAllText(f)) == app.Me)); app.Me = was;
    Is("leaving takes only Claudi out", await Press("ניתוק") && !app.Joined && File.ReadAllText(file).Contains("npx"), File.ReadAllText(file)); File.WriteAllText(file, "{ not json"); Is("a file that cannot be read is left alone", app.Look() == AppBrain.Stand.Spoilt && !app.Set(true) && File.ReadAllText(file) == "{ not json" && await Until(() => Of("הצגת הקובץ") != null, 6)); await Look("app-spoilt");
    Is("the program of Claude Code is not the app", !ClaudeApp.Its(@"C:\Users\dana\.local\bin\claude.exe") && ClaudeApp.Its(@"C:\Program Files\WindowsApps\Claude_1.0_x64__pzs8sxrjxfjjc\app\claude.exe") && ClaudeApp.Its(@"C:\Users\dana\AppData\Local\AnthropicClaude\claude.exe"));
    Directory.Delete(place, true); h.Servers = []; h.Picks = []; h.Now = LocalHouse.Stand.None; s.Set("localModel", ""); Choose(0); Is("back to Claude Code", s.Text("brain") == "cli" && await Until(() => stage.Agent.Mind == stage.Agent.Brain, 4)); w.Close(); stage.Card.Close(true); stage.Browse = browse; await Yes();
  }

  /// <summary>The window that asks: only a press on it is a yes.</summary>
  async Task Yes() {
    var ui = stage.Ball.Dispatcher; Task<bool> Ask(string what, double seconds = 20) => Task.Run(() => Consent.Ask(ui, folder, Gate.Delete, what, seconds)); void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, b));
    var a = Ask("למחוק את התיקייה «חשבוניות ישנות»\n\u202Eתודה"); Is("a risky step opens a window", await Until(() => Consent.Up is { IsLoaded: true }, 5)); var w = Consent.Up!; Is("a yes cannot be pressed at once, and the no has the keyboard", !w.Yes.IsEnabled && await Until(() => w.No.IsKeyboardFocused, 3)); Is("what it says is one plain line", w.Shown == "למחוק את התיקייה «חשבוניות ישנות» תודה", w.Shown);
    Is("soon it can", await Until(() => w.Yes.IsEnabled, 3)); Shot("consent"); Is("nothing went on without an answer", !a.IsCompleted); Click(w.Yes); Is("a yes is a yes", await a && Consent.Up == null);
    a = Ask("לשלוח את ההודעה"); await Until(() => Consent.Up is { IsLoaded: true }, 5); Click(Consent.Up!.No); Is("a no is a no", !await a);
    a = Ask("לשלוח את ההודעה"); await Until(() => Consent.Up?.No.IsKeyboardFocused == true, 5); await Task.Run(() => Win.Chord([0x1B])); Is("Escape is a no", !await a); var t = Stopwatch.StartNew(); Is("no answer is a no", !await Ask("לשלוח את ההודעה", 1.5) && t.Elapsed.TotalSeconds < 5 && Consent.Up == null);
  }
}
