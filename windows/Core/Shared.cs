// Shared: what goes with the user from one computer to the next: standing instructions, memory, and the history of what was asked.
// Everything is written on this computer first, and without an account none of it leaves it. With an account a change waits in line, is sent in order, and then the whole picture is taken from there.
// The same rules as in the Mac app (app/Sources/Shared.swift), and tried against the same service.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed record Kept(string Id, string Text);                                      // one line of the instructions or of the memory
public sealed record Machine(string Id, string Name, string Kind, double Seen);
/// <summary>One request and what came of it. Stays: asked while the history was kept on this computer.</summary>
public sealed record Turn(string Id, double At, string Asked, string Answer = "", string By = "", string From = "", bool Stays = false) {
  public DateTime Day => DateTimeOffset.FromUnixTimeMilliseconds((long)At).LocalDateTime;
}
public enum What { Rules, Notes }
public enum Added { Saved, Known, Empty, Full }

public sealed class Shared {
  public const string Offline = "אין כרגע קשר עם החשבון. מה שמשתנה נשמר במחשב ויעבור כשהקשר יחזור.", Cut401 = "החיבור של המחשב הזה לחשבון בוטל. כל מה שנשמר כאן נשאר במחשב, ואפשר להתחבר שוב.";
  public static int Most(What w) => w == What.Rules ? 40 : 120;
  public static int Long(What w) => w == What.Rules ? 500 : 300;
  sealed record Step(string Act, What What, string Id = "", string Text = "");           // a change the account has not heard of yet: add, edit, drop, wipe
  sealed class CutOff : Exception { }
  sealed class Later : Exception { }

  /// <summary>How the account is reached: method, path under /api/v1/me/, body, and back come the status and the answer. It throws when there is no connection.</summary>
  public Func<string, string, object?, Task<(int Code, J Body)>>? Wire;
  /// <summary>Something here is different now. It comes on any thread.</summary>
  public event Action? Changed; public event Action? Left;
  readonly object l = new(), file = new(); readonly string dir;
  readonly List<Kept>[] book = [[], []]; readonly List<Step> steps = []; List<Machine> machines = []; string me = "", owner = ""; bool joined, history = true;
  List<Turn> past = []; double seq, wiped; readonly HashSet<string> unsent = [], dropped = [];
  Turn? open; bool running, again, queued; double wait = 30; string? word; Task pen = Task.CompletedTask;

  public Shared(string dir) {
    this.dir = dir;
    if (Read("shared.json") is { IsObject: true } b) {
      book[0] = Lines(b["rules"]); book[1] = Lines(b["notes"]); me = b["this"].Text; owner = b["owner"].Text; joined = b["joined"].Yes; history = !b.Has("history") || b["history"].Yes; machines = Machines(b["machines"]);
      foreach (var s in b["steps"].Items) if (s["act"].Text is "add" or "edit" or "drop" or "wipe") steps.Add(new(s["act"].Text, s["what"].Text == "rules" ? What.Rules : What.Notes, s["id"].Text, s["text"].Text));
    } else Older();
    if (Read("history.json") is { IsObject: true } p) {
      past = p["turns"].Items.Select(One).OfType<Turn>().ToList(); seq = p["seq"].Number; wiped = p["wiped"].Number; foreach (var x in p["unsent"].Items) unsent.Add(x.Text); foreach (var x in p["dropped"].Items) dropped.Add(x.Text);
    }
  }
  /// <summary>The versions before this one kept both in text files.</summary>
  void Older() {
    var any = false; string At(What w) => Path.Combine(dir, w == What.Rules ? "rules.md" : "memory.md");
    foreach (var w in Both) {
      if (!File.Exists(At(w))) continue; any = true; foreach (var line in File.ReadAllLines(At(w), Encoding.UTF8)) foreach (var x in Pieces(line.TrimStart('-', ' '), Long(w))) if (book[(int)w].All(k => k.Text != x)) book[(int)w].Add(new(Fresh(), x));
      var over = book[(int)w].Count - Most(w); if (over > 0 && w == What.Notes) book[1].RemoveRange(0, over);
    }
    if (!any || !Write()) return; foreach (var w in Both) try { if (File.Exists(At(w))) File.Move(At(w), Path.ChangeExtension(At(w), null) + ".before-" + Stamp() + ".md"); } catch (IOException e) { Log.Write("shared: " + e.Message); }
  }
  static readonly What[] Both = [What.Rules, What.Notes];

  // ---- what there is
  T In<T>(Func<T> f) { lock (l) return f(); }
  public List<Kept> All(What w) => In(() => book[(int)w].ToList());
  public List<string> Texts(What w) => In(() => book[(int)w].Select(x => x.Text).ToList());
  public List<Turn> Turns => In(() => past.ToList());
  public List<Machine> Computers => In(() => machines.ToList());
  public string This => In(() => me);
  public string Owner => In(() => owner);
  public bool Joined => In(() => joined);
  public bool History => In(() => history);
  /// <summary>What the user should know about the account, nothing when all is well.</summary>
  public string? Trouble => In(() => word);
  public bool Busy => In(() => running);
  public int Waiting => In(() => steps.Count + dropped.Count + (wiped > 0 ? 1 : 0) + (history ? unsent.Count : 0));
  /// <summary>For Claude: one line each. When not everything fits, the latest stay.</summary>
  public string Text(What w, int most) { var o = new List<string>(); var n = 0; foreach (var k in Enumerable.Reverse(All(w))) { n += k.Text.Length + 3; if (n > most) break; o.Add("- " + k.Text); } o.Reverse(); return string.Join("\n", o); }

  // ---- instructions and memory: changed here at once, in the account as soon as it can be reached
  public Added Add(What w, string raw) {
    var t = Tidy(raw, Long(w)); if (t.Length == 0) return Added.Empty;
    lock (l) {
      var all = book[(int)w]; if (all.Any(x => x.Text == t)) return Added.Known;
      if (all.Count >= Most(w)) { if (w == What.Rules) return Added.Full; all.RemoveAt(0); }      // an old memory makes room, an instruction never disappears by itself
      var k = new Kept(Fresh(), t); all.Add(k); Put("add", w, k.Id, t);
    }
    Did(); return Added.Saved;
  }
  public void Edit(What w, string id, string raw) {
    var t = Tidy(raw, Long(w)); if (t.Length == 0) { Drop(w, id); return; }
    lock (l) {
      var all = book[(int)w]; var i = all.FindIndex(x => x.Id == id); if (i < 0 || all[i].Text == t) return;
      if (all.Any(x => x.Text == t)) all.RemoveAt(i); else all[i] = all[i] with { Text = t }; Put("edit", w, id, t);
    }
    Did();
  }
  public bool Drop(What w, string id) { lock (l) { if (book[(int)w].RemoveAll(x => x.Id == id) == 0) return false; Put("drop", w, id); } Did(); return true; }
  public void WipeNotes() { lock (l) { book[1].Clear(); Put("wipe", What.Notes); } Did(); }
  /// <summary>The lines that hold these words, for "forget that" and "not X, but Y".</summary>
  public List<Kept> Like(What w, string words) {
    var t = Tidy(words, 200); if (t.Length <= 2) return []; var c = CultureInfo.InvariantCulture.CompareInfo;
    return All(w).Where(x => c.IndexOf(x.Text, t, CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace) >= 0).ToList();
  }
  void Put(string act, What w, string id = "", string t = "") { if (joined) steps.Add(new(act, w, id, t)); }
  void Did() { lock (l) if (word != Offline) word = null; Save(); Changed?.Invoke(); Sync(); }

  // ---- history
  /// <summary>The user asked for something. more: it was added to a request that is still being worked on.</summary>
  public void Said(string s, bool more) {
    var t = Tidy(s, 2000); if (t.Length == 0) return;
    lock (l) { if (open?.Asked == t) return; if (more && open != null) open = open with { Asked = open.Asked + "\n" + t }; else { Shelve(); open = new(Guid.NewGuid().ToString(), Math.Max(Now(), past.Count > 0 && past[0].At < Now() + 1000 ? past[0].At + 1 : 0), t); } }
  }
  /// <summary>The end of a turn. asked: the words it began with; a turn that a background job's answer began belongs to the request the job was started for.</summary>
  public void Answered(string s, string asked = "") => Close(s, asked, true);
  /// <summary>An answer that the user was shown as it is. It can come in the middle of another request.</summary>
  public void Helped(string s, string asked) => Close(s, asked, false);
  void Close(string s, string asked, bool end) {
    var t = s.Trim(); var q = Tidy(asked, 2000); bool Fits(Turn x) => q.Length > 0 && Tidy(x.Asked, 2000).StartsWith(q, StringComparison.Ordinal); string With(string was) => was.Length == 0 || t.Length == 0 ? was + t : was + "\n\n" + t;
    lock (l) {
      if (open != null && (end || Fits(open))) { open = open with { Answer = With(open.Answer) }; if (!end) return; Shelve(); }
      else {
        if (t.Length == 0) return; var i = -1; var seen = 0;
        for (var n = 0; n < past.Count && seen < 60 && i < 0; n++) { if (past[n].By.Length > 0 && past[n].By != me) continue; seen++; if (q.Length == 0 ? Now() - past[n].At < 1_800_000 : Fits(past[n])) i = n; }
        if (i < 0 || past[i].Answer.EndsWith(t, StringComparison.Ordinal)) return;
        past[i] = past[i] with { Answer = Cut(With(past[i].Answer), 6000) }; if (history && !past[i].Stays) unsent.Add(past[i].Id);
      }
    }
    Save(); Changed?.Invoke(); Sync();
  }
  void Shelve() {
    if (open is not { } t) return; open = null; past.Insert(0, t with { Answer = Cut(t.Answer, 6000), Stays = !history });
    if (past.Count > 500) past.RemoveRange(500, past.Count - 500); if (history) unsent.Add(t.Id);
  }
  /// <summary>One turn, or all of them: gone here at once, and from the account too when the history goes there.</summary>
  public void Forget(string? id) {
    lock (l) {
      var there = joined && history;
      if (id != null) { past.RemoveAll(x => x.Id == id); unsent.Remove(id); if (there) dropped.Add(id); } else { past.Clear(); unsent.Clear(); dropped.Clear(); wiped = there ? Now() : 0; }
    }
    Did();
  }
  /// <summary>The switch. What was asked while it was off stays on this computer for good.</summary>
  public void Share(bool on) {
    lock (l) { history = on; if (!on) { for (var i = 0; i < past.Count; i++) if (unsent.Contains(past[i].Id)) past[i] = past[i] with { Stays = true }; unsent.Clear(); dropped.Clear(); wiped = 0; } }
    Did();
  }

  // ---- the account
  /// <summary>This computer was let in. All that is kept here goes there, and what is there comes here.</summary>
  public void Join() {
    lock (l) {
      joined = true; steps.Clear(); word = null; wait = 30;
      foreach (var w in Both) { var all = book[(int)w]; for (var i = 0; i < all.Count; i++) { all[i] = new(Fresh(), all[i].Text); Put("add", w, all[i].Id, all[i].Text); } }
      seq = 0; dropped.Clear(); wiped = 0; unsent.Clear(); if (history) foreach (var t in past) if (!t.Stays) unsent.Add(t.Id);
    }
    Did();
  }
  /// <summary>Out of the account. What is here stays here. False: the account could not be told.</summary>
  public async Task<bool> Leave() { bool told; try { told = await Call("DELETE", "devices/this").ConfigureAwait(false) != null; } catch (CutOff) { told = true; } catch (Later) { told = false; } Out(null); return told; }
  /// <summary>There is no key to the account any more, and the user has to come in again.</summary>
  public void Out(string? why) { lock (l) { joined = false; steps.Clear(); machines = []; me = owner = ""; seq = 0; dropped.Clear(); wiped = 0; word = why; } Left?.Invoke(); Save(); Changed?.Invoke(); }
  public Task<bool> Rename(string id, string name) => Once("PUT", "devices/" + id, new Dictionary<string, object?> { ["name"] = name });
  public Task<bool> Remove(string id) => Once("DELETE", "devices/" + id);
  async Task<bool> Once(string m, string p, object? b = null) {
    try { if (await Call(m, p, b).ConfigureAwait(false) is not { } o) return false; Take(o); Save(); Changed?.Invoke(); return true; } catch (CutOff) { Out(Cut401); return false; } catch (Later) { return false; }
  }

  /// <summary>One round at a time. A wish that comes in the middle of a round is fulfilled right after it.</summary>
  public void Sync() {
    lock (l) { if (!joined || Wire == null) return; if (running) { again = true; return; } running = true; }
    Task.Run(async () => {
      while (true) {
        lock (l) again = false;
        try { await Meet().ConfigureAwait(false); lock (l) { wait = 30; if (word == Offline) word = null; } }
        catch (CutOff) { bool was; lock (l) { running = false; was = joined; } if (was) Out(Cut401); return; }
        catch (Exception e) {
          if (e is not Later) Log.Write("shared: " + e); double s; lock (l) { running = false; if (joined) word = Offline; s = wait; wait = Math.Min(900, wait * 2); }
          _ = Task.Delay(TimeSpan.FromSeconds(s)).ContinueWith(_ => Sync(), TaskScheduler.Default); Changed?.Invoke(); return;
        }
        lock (l) { if (again) continue; running = false; break; }
      }
      Changed?.Invoke();
    });
  }

  async Task Meet() {
    J? o = null;
    while (true) {
      Step s; lock (l) { if (steps.Count == 0) break; s = steps[0]; }
      var name = s.What == What.Rules ? "rules" : "notes"; var whole = s.Act is "add" or "wipe"; var lost = !whole && s.Id.StartsWith("new-", StringComparison.Ordinal);        // lost: a line that was refused, so there is nothing to change
      var r = lost ? null : await Call(s.Act == "add" ? "POST" : s.Act == "edit" ? "PUT" : "DELETE", whole ? name : name + "/" + s.Id, s.Act is "add" or "edit" ? new Dictionary<string, object?> { ["text"] = s.Text } : null).ConfigureAwait(false);
      if (r != null) o = r;
      lock (l) {
        if (steps.Count > 0 && ReferenceEquals(steps[0], s)) {
          steps.RemoveAt(0);
          if (s.Act == "add") {
            var there = r is { } x ? Lines(x[name]) : []; var real = (there.LastOrDefault(k => k.Text == s.Text) ?? there.LastOrDefault())?.Id;
            if (real == null) word = "ההנחיה ״" + Cut(s.Text, 60) + "״ לא נכנסה לחשבון: יש בו כבר " + Most(s.What) + ".";
            else {
              for (var i = 0; i < steps.Count; i++) if (steps[i].Id == s.Id) steps[i] = steps[i] with { Id = real };
              var all = book[(int)s.What]; if (all.Any(k => k.Id == real)) all.RemoveAll(k => k.Id == s.Id); else for (var i = 0; i < all.Count; i++) if (all[i].Id == s.Id) all[i] = all[i] with { Id = real };
            }
          }
        }
      }
      Save();
    }
    o ??= await Call("GET", "").ConfigureAwait(false);
    if (o is { } got) { Take(got); Save(); Changed?.Invoke(); }
    if (!History) return;

    double w; lock (l) w = wiped; if (w > 0) { await Call("DELETE", "turns?until=" + ((long)w).ToString(CultureInfo.InvariantCulture)).ConfigureAwait(false); lock (l) { if (wiped == w) wiped = 0; seq = 0; } Save(); }
    foreach (var id in In(() => dropped.ToList())) { await Call("DELETE", "turns/" + id).ConfigureAwait(false); lock (l) dropped.Remove(id); Save(); }
    while (true) {
      var part = new List<Turn>(); double from;
      lock (l) {
        unsent.IntersectWith(past.Select(x => x.Id)); var size = 0; from = seq;
        foreach (var t in past) { if (!unsent.Contains(t.Id)) continue; size += Math.Min(Encoding.UTF8.GetByteCount(t.Asked), 8000) + Math.Min(Encoding.UTF8.GetByteCount(t.Answer), 24000) + 400; if (part.Count == 60 || size >= 220_000) break; part.Add(t); }
      }
      var r = part.Count == 0 ? await Call("GET", "turns?after=" + ((long)from).ToString(CultureInfo.InvariantCulture)).ConfigureAwait(false) : await Call("POST", "turns", new Dictionary<string, object?> { ["turns"] = part.Select(Send).ToList(), ["after"] = from }).ConfigureAwait(false);
      if (r is not { } a) return; bool more;
      lock (l) {
        if (!history || wiped > 0 || !joined) return;                                            // erased, or switched off, while this was on its way
        foreach (var t in part) if (past.Find(x => x.Id == t.Id)?.Answer == t.Answer) unsent.Remove(t.Id);
        Merge(a); more = part.Count > 0 && unsent.Count > 0;
      }
      Save(); if (!more) return;
    }
  }
  void Take(J o) {
    lock (l) {
      if (!joined) return; if (o["this"].TextOrNull is { } t) me = t; if (o["account"].TextOrNull is { } a) owner = a; machines = Machines(o["devices"]);
      if (steps.Count == 0) { book[0] = Lines(o["rules"]); book[1] = Lines(o["notes"]); }        // what changed here in the meantime is sent first
    }
  }
  void Merge(J o) {
    var cleared = o["cleared"].Number; var gone = new HashSet<string>(o["gone"].Items.Select(x => x.Text)); var fresh = o["turns"].Items.Select(One).OfType<Turn>().ToList(); var ids = new HashSet<string>(fresh.Select(x => x.Id)); ids.ExceptWith(unsent);
    var all = past.Where(t => !ids.Contains(t.Id) && !gone.Contains(t.Id) && (t.At > cleared || unsent.Contains(t.Id))).Concat(fresh.Where(t => ids.Contains(t.Id) && !dropped.Contains(t.Id)));
    past = all.OrderByDescending(t => t.At).ThenByDescending(t => t.Id, StringComparer.Ordinal).Take(500).ToList(); if (o["seq"].Try(out var n)) seq = n;
  }
  /// <summary>Nothing = refused for good, which is no reason to hold up the rest of the line.</summary>
  async Task<J?> Call(string m, string p, object? b = null) {
    if (Wire == null) throw new Later(); (int Code, J Body) r; try { r = await Wire(m, p, b).ConfigureAwait(false); } catch (Exception) { throw new Later(); }
    if (r.Code == 200) return r.Body; if (r.Code == 401) throw new CutOff(); if (r.Code is >= 400 and < 500 and not 408 and not 429) return null; throw new Later();
  }

  // ---- files and small tools
  static Dictionary<string, object?> Send(Turn t) => new() { ["id"] = t.Id, ["at"] = Math.Round(t.At), ["asked"] = Cut(t.Asked, 2000), ["answer"] = Cut(t.Answer, 6000), ["done"] = new List<object?>() };
  static Turn? One(J o) => o["id"].TextOrNull is { } i && o["at"].Try(out var at) && o["asked"].TextOrNull is { } a ? new(i, at, a, o["answer"].Text, o["by"].Text, o["from"].Text, o["stays"].Yes) : null;
  static List<Kept> Lines(J o) => o.Items.Where(x => x["id"].TextOrNull != null && x["text"].TextOrNull != null).Select(x => new Kept(x["id"].Text, x["text"].Text)).ToList();
  static List<Machine> Machines(J o) => o.Items.Where(x => x["id"].TextOrNull != null).Select(x => new Machine(x["id"].Text, x["name"].Text, x["kind"].Text, x["seen"].Number)).ToList();
  static double Now() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
  static string Stamp() => DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture);
  static string Fresh() => "new-" + Guid.NewGuid();
  J Read(string f) {
    var at = Path.Combine(dir, f); if (!File.Exists(at)) return default;
    if (Json.TryParse(File.ReadAllText(at, Encoding.UTF8), out var j) && j.IsObject) return j;
    try { File.Move(at, Path.Combine(dir, "unreadable-" + Stamp() + "-" + f)); } catch (IOException e) { Log.Write("shared: " + e.Message); } return default;   // set aside, never written over
  }
  /// <summary>Changes that come together are written once, one writing after the other, and not on the thread that asked.</summary>
  void Save() { lock (l) { if (queued) return; queued = true; pen = pen.ContinueWith(_ => { lock (l) queued = false; Write(); }, CancellationToken.None, TaskContinuationOptions.None, TaskScheduler.Default); } }
  public void Flush() { Task t; lock (l) t = pen; t.Wait(5000); }
  bool Write() {
    static object? List(List<Kept> k) => k.Select(x => new Dictionary<string, object?> { ["id"] = x.Id, ["text"] = x.Text }).ToList();
    lock (file) {
      Dictionary<string, object?> b, p;
      lock (l) {
        b = new() {
          ["rules"] = List(book[0]), ["notes"] = List(book[1]), ["this"] = me, ["owner"] = owner, ["joined"] = joined, ["history"] = history, ["steps"] = steps.Select(s => new Dictionary<string, object?> { ["act"] = s.Act, ["what"] = s.What == What.Rules ? "rules" : "notes", ["id"] = s.Id, ["text"] = s.Text }).ToList(),
          ["machines"] = machines.Select(m => new Dictionary<string, object?> { ["id"] = m.Id, ["name"] = m.Name, ["kind"] = m.Kind, ["seen"] = m.Seen }).ToList(),
        };
        p = new() {
          ["turns"] = past.Select(t => new Dictionary<string, object?> { ["id"] = t.Id, ["at"] = t.At, ["asked"] = t.Asked, ["answer"] = t.Answer, ["by"] = t.By, ["from"] = t.From, ["stays"] = t.Stays }).ToList(),
          ["seq"] = seq, ["unsent"] = unsent.ToList(), ["dropped"] = dropped.ToList(), ["wiped"] = wiped,
        };
      }
      try { Store.Put(Path.Combine(dir, "shared.json"), Json.Write(b)); Store.Put(Path.Combine(dir, "history.json"), Json.Write(p)); return true; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("shared: " + e.Message); return false; }
    }
  }
  public static string Cut(string s, int n) => s.Length <= n ? s : s.Substring(0, char.IsHighSurrogate(s[n - 1]) ? n - 1 : n);
  public static string Tidy(string s, int n) => Cut(Regex.Replace(s, @"[\s\ufeff]+", " ").Trim(), n).Trim();
  /// <summary>A long line in parts that fit, each ending where a sentence or a word ends.</summary>
  public static List<string> Pieces(string s, int n) {
    var rest = Tidy(s, 100_000); var o = new List<string>();
    while (rest.Length > n) { var head = Cut(rest, n); var end = head.LastIndexOf(". ", StringComparison.Ordinal) + 1; if (end <= 0) end = head.LastIndexOf(' '); if (end <= 0) end = head.Length; o.Add(head.Substring(0, end).Trim()); rest = rest.Substring(end).Trim(); }
    o.Add(rest); return o.Where(x => x.Length > 0).ToList();
  }

  // ---- what Claude keeps about the user
  /// <summary>
  /// A line of the memory, or a standing instruction. An instruction steers every later conversation, so it takes the user's own words in this very turn, and words that ask for something lasting:
  /// a page, a message or a background job cannot plant one. The same for erasing.
  /// </summary>
  public string Keep(string fact, bool asked, string instead, string forget, string spoke) {
    fact = Tidy(fact, 2000); var old = Tidy(instead, 200); var gone = Tidy(forget, 200); var own = spoke.Trim().Length > 0; var o = new List<string>();
    if (gone.Length > 0) {
      if (!own) return "nothing erased: only the user can ask for that";
      var hits = Both.SelectMany(w => Like(w, gone).Select(k => (w, k))).ToList();
      if (hits.Count > 3) return $"nothing erased: {hits.Count} lines have these words. Use more words of the one they mean: " + string.Join(", ", hits.Take(12).Select(h => "«" + h.k.Text + "»"));
      foreach (var (w, k) in hits) Drop(w, k.Id); o.Add(hits.Count == 0 ? $"nothing is kept with the words «{gone}»; use words of the line itself" : "erased: " + string.Join(", ", hits.Select(h => "«" + h.k.Text + "»")));
    }
    if (fact.Length <= 3) return o.Count == 0 ? "nothing to save" : string.Join(". ", o);
    var rule = asked && own && Lasting(spoke); var what = rule ? What.Rules : What.Notes; var was = old.Length == 0 ? [] : Like(what, old); var name = rule ? "a standing instruction" : "memory";
    if (was.Count == 1) { Edit(what, was[0].Id, fact); o.Add($"saved as {name}, instead of «{was[0].Text}»"); }
    else {
      if (rule && old.Length > 0) foreach (var k in Like(What.Notes, old).Take(3)) Drop(What.Notes, k.Id);        // what was only remembered has become an instruction
      switch (Add(what, fact)) {
        case Added.Saved: o.Add("saved as " + name); if (was.Count <= 3) foreach (var k in was) Drop(what, k.Id); break;
        case Added.Known: o.Add("already known"); break;
        case Added.Empty: o.Add("nothing to save"); break;
        default: o.Add($"NOT saved: there are already {Most(what)} standing instructions. Ask which one to replace (instead) or to erase (forget)"); break;
      }
    }
    if (asked && !rule) o.Add("not as a standing instruction, because they did not ask for one in their own words just now");
    return string.Join(". ", o);
  }
  public static bool Lasting(string s) => Regex.IsMatch(s, @"מהיום|מהרגע|מעכשיו|מעתה|והלאה|תמיד|אף פעם|לעולם|לנצח|בכל פעם|כל פעם|בפעם הבאה|פעמים הבאות|להבא|קבוע|(^|\s)ו?(אל|לא) ת|(^|\s)ו?כש[אהי]|(^|\s)ו?כל (בוקר|ערב|יום|שבוע)|הנחי|הנחה|(^|\s)ה?כלל|תזכו?ר|זכור|תתרגל|from now on|always|never|every time|next time|whenever|remember|instruction|rule", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
}
