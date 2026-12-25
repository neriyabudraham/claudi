// Linking: how a service gets connected, step by step, without a window: what is being connected, what it asks for, what came of it. The page in the settings only shows this.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed class Linking(Links hub, string home) {
  public sealed record Offer(string Id, string Name, string About, string Url);
  /// <summary>Services that were seen to accept a new app with one press (dynamic registration), and ours.</summary>
  public static readonly Offer[] Ready = [
    new("botomat", "בוטומט", "וואטסאפ, אנשי קשר ובוטים", "https://botomat.co.il/mcp"), new("hebdate", "תאריך עברי", "חגים, פרשה וזמני היום. בלי הרשמה", "https://date.botomat.co.il/mcp"),
    new("monday", "monday", "לוחות ומשימות", "https://mcp.monday.com/mcp"), new("notion", "Notion", "דפים ומאגרים", "https://mcp.notion.com/mcp"),
    new("clickup", "ClickUp", "משימות ופרויקטים", "https://mcp.clickup.com/mcp"), new("todoist", "Todoist", "רשימת משימות", "https://ai.todoist.net/mcp"),
    new("airtable", "Airtable", "טבלאות", "https://mcp.airtable.com/mcp"), new("canva", "Canva", "עיצובים", "https://mcp.canva.com/mcp"),
    new("wix", "Wix", "ניהול אתרים", "https://mcp.wix.com/mcp"), new("stripe", "Stripe", "תשלומים ולקוחות", "https://mcp.stripe.com"),
    new("atlassian", "Jira ו-Confluence", "משימות ומסמכים של Atlassian", "https://mcp.atlassian.com/v1/mcp"), new("linear", "Linear", "משימות לצוותי פיתוח", "https://mcp.linear.app/mcp"),
    new("sentry", "Sentry", "תקלות באתרים ובאפליקציות", "https://mcp.sentry.dev/mcp"), new("vercel", "Vercel", "אתרים והעלאות", "https://mcp.vercel.com"), new("supabase", "Supabase", "בסיסי נתונים", "https://mcp.supabase.com/mcp"),
  ];
  public event Action? Changed; public event Action? Joined;
  /// <summary>Busy: what is being connected right now. Word: what came of it. Draft: a program that would run here, shown whole before it does. Wants: a service that waits for its key.</summary>
  public string Busy { get; private set; } = ""; public string Word { get; private set; } = ""; public LinkDraft? Draft { get; private set; } public Link? Wants { get; private set; } public IReadOnlyList<LinkDraft>? Here { get; private set; }
  int turn;                                                                  // an answer that comes after the user pressed something else is not shown

  public Task Look(string text) {
    Clear(); var found = Links.Drafts(text); if (found.Count == 1) return Take(found[0]);
    if (found.Count > 1) Here = found; else Word = "לא הצלחתי להבין את זה. מדביקים כתובת שמתחילה ב-https, או את הקטע שהשירות נותן להעתקה."; Tell(); return Task.CompletedTask;
  }
  public Task Take(LinkDraft d) {
    Clear(); var k = d.Link; if (k.Kind == LinkKind.Local) { Draft = d with { Link = k with { Id = hub.Id(k.Name) } }; Tell(); return Task.CompletedTask; }
    return Reach(k.Url, "", k.Auth == LinkAuth.Bearer ? "Bearer " + d.Secret : k.Auth == LinkAuth.Header ? d.Secret : "", k.Auth == LinkAuth.Header ? k.Field : null);
  }
  public Task Reach(string url, string name, string key = "", string? field = null) {
    var shown = name.Length > 0 ? name : Uri.TryCreate(url.Contains("://") ? url : "https://" + url, UriKind.Absolute, out var u) && u.Host.Length > 0 ? u.Host : "השירות";
    return Go(shown, async mine => {
      var f = await hub.Probe(url, key, name, field); if (!mine()) return;
      if (f.Need == LinkNeed.Key) { Busy = ""; Wants = f.Link; Tell(); } else if (f.Need == LinkNeed.SignIn) await Enter(f.Link, true, mine); else Finish(f.Link, hub.Add(f.Link, f.Secret, f.Known));
    });
  }
  /// <summary>The sign-in goes on in the browser. A service that never got through is not left in the list.</summary>
  async Task Enter(Link k, bool fresh, Func<bool> mine) {
    if (fresh) hub.Add(k);
    try { await hub.SignIn(k); await Seen(k.Id); if (mine()) { Finish(k, true); Joined?.Invoke(); } else if (fresh) hub.Drop(k.Id); } catch { if (fresh) hub.Drop(k.Id); throw; }
  }
  async Task Seen(string id) { var s = await hub.Refresh(id); if (s.Step == LinkStep.Trouble && s.Why != null) throw s.Why; }
  public Task Again(Link k) {
    var key = hub.State(k.Id).Why?.Code == Snag.Key; if (key && k.Auth != LinkAuth.OAuth) { Clear(); Wants = k; Tell(); return Task.CompletedTask; }
    return Go(k.Name, async mine => { if (key) { await Enter(k, false, mine); return; } await Seen(k.Id); if (mine()) Finish(k, true); });
  }
  public Task Unlock(string key) {
    var t = key.Trim(); if (Wants is not { } k || t.Length == 0) return Task.CompletedTask;
    if (hub.Get(k.Id) == null) return Reach(k.Kind == LinkKind.Api && k.Note.Length > 0 ? k.Note : k.Url, k.Name, t);
    return Go(k.Name, async mine => { if (!hub.Add(k, Links.Keyed(t).Secret)) { Finish(k, false); return; } await Seen(k.Id); if (mine()) Finish(k, true); });
  }
  /// <summary>They have seen the command and want it.</summary>
  public Task Begin() {
    if (Draft is not { } d) return Task.CompletedTask;
    return Go(d.Link.Name, async mine => {
      if (!hub.Add(d.Link, d.Secret)) { Finish(d.Link, false); return; }
      try { await Seen(d.Link.Id); } catch { hub.Drop(d.Link.Id); throw; }
      if (mine()) Finish(d.Link, true); else hub.Drop(d.Link.Id);
    });
  }
  public void Stop() { turn++; hub.GiveUp(); Busy = ""; Tell(); }
  public void Close() { Wants = null; Draft = null; Tell(); }
  public async Task Search() {
    Word = ""; var all = await Task.Run(() => Links.Scan(home)); var mine = hub.All;
    Here = all.Select(x => x.Draft).Where(d => !mine.Any(x => Same(x, d.Link))).ToList(); Tell();
  }

  static bool Same(Link a, Link b) => a.Url == b.Url && a.Run.SequenceEqual(b.Run);
  void Clear() { Word = ""; Wants = null; Draft = null; }
  void Tell() => Changed?.Invoke();
  async Task Go(string name, Func<Func<bool>, Task> work) {
    hub.GiveUp(); var n = ++turn; Busy = name; Word = ""; Tell();
    try { await work(() => n == turn); } catch (Exception e) {
      if (n != turn) return; Busy = ""; var t = e as LinkTrouble; if (t == null && e is not OperationCanceledException) Log.Write("tools: " + e.GetType().Name + " " + e.Message);
      if (e is not OperationCanceledException) Word = "החיבור של \u2068" + name + "\u2069 לא הצליח: " + (t ?? new LinkTrouble(Snag.Offline)).Said + "."; Tell();
    }
  }
  void Finish(Link k, bool kept) {
    Busy = ""; if (!kept) { Word = new LinkTrouble(Snag.Locked).Said + "."; Tell(); return; }
    Draft = null; Wants = null; Here = Here?.Where(d => !Same(d.Link, k)).ToList(); var n = hub.Tools(k.Id).Count;
    Word = "\u2068" + k.Name + "\u2069 מחובר" + (n == 0 ? "." : n == 1 ? ", עם כלי אחד." : ", עם " + n + " כלים."); Tell();
  }

  public static string Say(Link k, LinkState s, int n) =>
    !k.On ? "כבוי" : s.Step == LinkStep.Trouble && s.Why != null ? s.Why.Said : s.Step == LinkStep.Checking ? "בודק…" : n == 0 ? (s.Step == LinkStep.Ready ? "מחובר" : "עוד לא נבדק") : n == 1 ? "כלי אחד" : n + " כלים";
  /// <summary>The one line on the first page.</summary>
  public static string Note(Links hub) {
    var on = hub.All.Where(x => x.On).ToList(); var stuck = on.Count(x => hub.State(x.Id).Step == LinkStep.Trouble);
    return stuck == 1 ? "אחד לא עובד כרגע" : stuck > 1 ? stuck + " לא עובדים כרגע" : on.Count == 0 ? "עוד לא חובר כלום" : on.Count == 1 ? "כלי אחד מחובר" : on.Count + " מחוברים";
  }
}
