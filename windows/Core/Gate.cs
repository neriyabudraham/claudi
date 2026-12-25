// Gate: what cannot be taken back needs the user's own word, and what they have asked for needs no second one. Enforced here, not only in the prompt.
// Free, always: reading, checks, runs, work in the background, their own files, whatever can be undone.
// With their word: sending to people, a live system, payment, deleting for good. "Send it" is the word; "wait for me" takes it back until they say so.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace Claudi;

public enum Stand { Asks, Waits, Silent }

public sealed partial class Gate {
  public string Word { get; }
  public string Asked { get; }
  Gate(string word, string asked) { Word = word; Asked = asked; }
  public override string ToString() => Word;

  const RegexOptions Loose = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
  public static bool Has(string s, string p) => Regex.IsMatch(s, p, Loose);

  // ---- what is it
  public static Gate? Step(string kind, string label) {
    if (kind is not ("click" or "double_click")) return null;
    var l = label.Trim(); if (l.Length is 0 or > 45) return null;
    if (Has(l, "^(send|post|publish|tweet|reply all|שלח|שליחה|שליחת|לשלוח|שלחי|פרסם|פרסום|לפרסם|שיתוף עכשיו)( |$)")) return Send;
    if (Has(l, "^(delete|remove|erase|empty recycle bin|discard|מחק|מחיקה|מחיקת|למחוק|הסר|הסרה|הסרת|להסיר|רוקן|ריקון|לרוקן)( |$)")) return Has(l, "filter|search|סינון|מסנן|פילטר|חיפוש") ? null : Delete;
    if (Has(l, "^(buy|pay|purchase|place order|checkout|subscribe|confirm payment|קנה|קנייה|לקנות|רכישה|רכישת|לרכוש|שלם|לשלם|תשלום|לתשלום|בצע הזמנה|אישור תשלום)( |$)")) return Pay;
    return null;
  }

  const string At = @"(^|[\s;&|(){`'""\\/=])";
  const string Fetch = @"\b(iwr|irm|curl|wget|Invoke-WebRequest|Invoke-RestMethod|DownloadString|DownloadFile|FromBase64String)\b";
  /// <summary>What a command is about to do, in PowerShell, cmd or bash.</summary>
  public static Gate? Shell(string c) {
    c = Regex.Replace(c, "`\r?\n", " ").Replace("`", "");                                // a tick hides nothing: Rem`ove-Item is Remove-Item
    if (Has(c, At + @"(format(\.com)?\s+[""']?[a-z]:|diskpart|vssadmin|bcdedit|wbadmin|manage-bde|takeown|icacls|runas|cmdkey|vaultcmd|mkfs\S*|sudo|gsudo)(\.exe)?(\s|$|[""'])")
      || Has(c, At + @"(Format-Volume|Clear-Disk|Initialize-Disk|Remove-Partition|Set-MpPreference|Add-MpPreference|Disable-ComputerRestore|Get-Credential)\b|\bcipher(\.exe)?\s+/w|-Verb\s+[""']?RunAs|PasswordVault|CredRead")
      || Has(c, @"\b(reg(\.exe)?\s+(add|delete|import|load|restore)\s[^;|]*(HKLM|HKEY_LOCAL_MACHINE)|(Set|New|Remove|Clear|Rename)-Item(Property)?\s[^;|]*(HKLM:|HKEY_LOCAL_MACHINE))")
      || Has(c, At + @"(powershell|pwsh)(\.exe)?\s[^;|]*-e(c|nc|ncodedcommand)?\s")) return Wide;
    var r = Removal(c); if (r == Wide) return Wide;
    if (Has(c, At + @"(shutdown|logoff|reboot)(\.exe)?(\s|$)|\b(Restart|Stop)-Computer\b")) return Restart;
    if (Has(c, At + @"(git\s+(-C\s+\S+\s+)?push|(npm|pnpm|yarn|cargo)\s+publish|twine\s+upload|(dotnet\s+)?nuget\s+push|gh\s+(release|pr)\s+(create|merge|delete|edit)|kubectl\s+(apply|delete|rollout|scale)|(vercel|firebase|netlify|fly|wrangler)\s[^;|]*(deploy|--prod)|terraform\s+(apply|destroy)|systemctl\s+(restart|stop|disable|start)|pm2\s+(restart|stop|delete)|nginx\s+-s|docker\s+(compose\s+)?[^;|]*\b(up|down|restart|stop|rm|kill|prune)\b)")) return Live;
    if (Has(c, @"\bSend-MailMessage\b") || Has(c, @"Outlook\.Application|mapi") && Has(c, @"\.Send\(")) return Send;
    if (r != null || Has(c, @"--delete\b|-X\s*[""']?DELETE|-Method\s+[""']?DELETE|\b(Clear-RecycleBin|Clear-Content|Remove-(?!Item\b|Variable\b|Job\b|Event\b|Module\b|PSDrive\b|PSSession\b|TypeData\b)\w+)\b|::Delete\(|\.Delete\(|\brobocopy\b[^;|]*/(mir|purge|move?)\b|git\s+(-C\s+\S+\s+)?(reset\s+[^;|]*--hard|clean\s+-\w*f)|\bwinget\s+(uninstall|remove)\b|-delete\b")) return Delete;
    if (Has(c, At + @"(iex|Invoke-Expression)\b") && Has(c, Fetch) || Has(c, Fetch) && Has(c, @"\|\s*(ba|z)?sh\b")
      || Has(c, At + @"(schtasks(\.exe)?\s+/(create|change|delete|run)|sc(\.exe)?\s+(create|config|delete|start|stop)|net(\.exe)?\s+(user|localgroup|stop|start|share)|netsh|setx|msiexec|choco\s+(install|upgrade)|winget\s+(install|upgrade)|reg(\.exe)?\s+(add|delete|import))(\.exe)?(\s|$)")
      || Has(c, @"\b(Register|Unregister|Enable|Disable|Set)-ScheduledTask\b|\b(New|Set|Restart|Stop|Start|Suspend)-Service\b|\b(New|Set|Remove|Enable|Disable)-NetFirewallRule\b|\bSet-ExecutionPolicy\b|\b(Add|Remove)-AppxPackage\b|CurrentVersion\\Run|SetEnvironmentVariable\([^)]*(User|Machine)")) return System;
    return null;
  }

  /// <summary>What a deletion is about to take: nothing that matters, things of theirs, or a whole folder of their life.</summary>
  static Gate? Removal(string c) {
    Gate? worst = null;
    foreach (Match m in Regex.Matches(c, At + @"(rm|rmdir|rd|ri|del|erase|trash|Remove-Item)(?=\s|$|[)}""'])([^;&|\n)}]*)", Loose)) {
      var undone = m.Groups[2].Value.Equals("trash", StringComparison.OrdinalIgnoreCase);
      var rest = Regex.Replace(m.Groups[3].Value, @"-(ErrorAction|EA|ErrorVariable|Filter|Exclude|Include)[\s:]+\S+", " ", Loose);
      var things = Regex.Matches(rest, @"""[^""]*""|'[^']*'|[^\s,]+").Cast<Match>().Select(x => x.Value.Trim('"', '\'').Replace('/', '\\'))
        .Where(x => x.Length > 0 && x[0] != '-' && !Regex.IsMatch(x, @"^\\[a-z]$", Loose) && !Has(x, @"^\d?>|^\$(true|null)$")).ToList();
      if (things.Any(Life)) { if (undone) { worst = Delete; continue; } return Wide; }
      if (undone || things.Count > 0 && things.All(Passing)) continue;
      worst = Delete;
    }
    return worst;
  }
  static bool Life(string p) => Has(p, @"^([a-z]:)?\\?(\*(\.\*)?)?$|^\.\\?(\*(\.\*)?)?$|^([a-z]:\\Users\\[^\\]+|~|\$HOME|\$\{HOME\}|\$env:(USERPROFILE|HOMEPATH|OneDrive|APPDATA|LOCALAPPDATA)|%(USERPROFILE|HOMEPATH|OneDrive|APPDATA|LOCALAPPDATA)%)(\\(Documents|Desktop|Downloads|Pictures|Videos|Music|OneDrive[^\\]*|AppData|AppData\\(Local|Roaming)|\.ssh))?\\?(\*(\.\*)?)?$|^([a-z]:|\$env:SystemDrive|%SystemDrive%)\\(Windows|Users|Program Files( \(x86\))?|ProgramData)(\\System32)?\\?(\*(\.\*)?)?$|^(\$env:|%)(windir|SystemRoot|ProgramFiles|ProgramData|SystemDrive)%?\\?(\*(\.\*)?)?$");
  /// <summary>Made by a run, and made again by the next one.</summary>
  static bool Passing(string p) => !p.Contains("..") && !p.Contains("$(")
    && Has(p, @"^((\$env:|%)(TEMP|TMP)%?|([a-z]:\\Users\\[^\\]+|~|\$HOME|\$env:USERPROFILE|%USERPROFILE%)\\AppData\\Local\\Temp|(\$env:|%)LOCALAPPDATA%?\\Temp)\\[^\s*]|(^|\\)(node_modules|dist|build|bin|obj|\.next|\.turbo|__pycache__|\.pytest_cache|coverage|\.vs|Thumbs\.db)\\?$|\.(tmp|log|pyc)$");

  // ---- did they ask for it
  static bool Goes(Gate g) => g == Live || g == System || g == Restart || g == Change;
  /// <summary>One sentence of theirs, about one kind of action.</summary>
  public static Stand Of(Gate g, string said) {
    var s = Regex.Replace(said, ToldWords, " ");
    var go = Has(s, AheadWords) && (Goes(g) || g != Wide && Has(s, g.Asked));
    if (Has(s, @"(^|[\s,.])ו?(אל|בלי|don't|do not|without|never)\s+(\S+\s+)?\S*(" + g.Asked + @")|(^|[\s,.])ו?לא\s+ל\S*(" + g.Asked + ")"))
      return go && !Has(s, @"(^|\s)ו?(אל\s+ת|בלי\s+ל|לא\s+ל)\S*(" + g.Asked + ")") ? Stand.Asks : Stand.Waits;
    if (Has(Regex.Replace(s, AheadWords, " "), HoldWords)) return Stand.Waits;
    return go || Has(s, g.Asked) ? Stand.Asks : Stand.Silent;
  }
  /// <summary>Several sentences: the last one that says anything about it decides.</summary>
  public static Stand Of(Gate g, IReadOnlyList<string> all) {
    for (var i = all.Count - 1; i >= 0; i--) { var s = Of(g, all[i]); if (s != Stand.Silent) return s; }
    return Stand.Silent;
  }
  /// <summary>Their own "yes", and no "no" or "wait" next to it.</summary>
  public static bool Yes(string s) => Regex.IsMatch(s, @"(^|\s)(כן|אוקיי|אוקי|בטח|מאשר|מאשרת|מאושר|אישור|יאללה|סבבה|תעשה|קדימה|yes|ok)", Loose) && !Regex.IsMatch(s, @"(^|\s)(לא|אל|רגע|עצור)(\s|$|[,.])");
  public static string Plain(string s) {
    var b = new StringBuilder(); foreach (var c in s.ToLowerInvariant()) b.Append(char.IsLetterOrDigit(c) ? c : ' ');
    return string.Join(" ", b.ToString().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries));
  }
  /// <summary>turn = their sentences since they turned to him; question = what he asked them just before, if they answered; quote = the words Claude says ask for this; lately = what they said themselves in the last half hour.</summary>
  public static Stand Agreed(Gate g, IReadOnlyList<string> turn, string? question, string quote, IReadOnlyList<string> lately) {
    if (g == Wide) return Stand.Silent;
    var now = Of(g, turn); if (now != Stand.Silent) return now;
    if (g != Pay && turn.Any(x => Has(x, AheadWords)) && Of(g, lately) == Stand.Asks) return Stand.Asks;              // "עד הסוף", about what they asked for a moment ago
    if (g == Change && Of(g, lately.Skip(Math.Max(0, lately.Count - 3)).ToList()) == Stand.Asks) return Stand.Asks;    // the detail they add belongs to what they asked for a sentence ago
    if (question != null && turn.Count > 0 && Yes(turn[turn.Count - 1]) && Has(question, g.Asked)) return Stand.Asks;
    var q = Plain(quote); var at = -1;
    if (q.Length >= 4) for (var i = lately.Count - 1; i >= 0 && at < 0; i--) if ((" " + Plain(lately[i]) + " ").Contains(" " + q + " ")) at = i;
    if (at < 0 || Of(g, lately[at]) == Stand.Waits || Of(g, quote) != Stand.Asks) return Of(g, lately) == Stand.Waits ? Stand.Waits : Stand.Silent;
    return lately.Skip(at + 1).Any(x => Of(g, x) == Stand.Waits) ? Stand.Waits : Stand.Asks;
  }
}

/// <summary>What the user said, and what waits for their yes.</summary>
public sealed class Conversation {
  public readonly record struct Held(string What, DateTime At);
  readonly object key = new();
  readonly List<(string text, DateTime at)> said = [];
  readonly List<string> turn = [];
  /// <summary>The user's own words in this turn. Nothing when an answer of a background job began it.</summary>
  public string Spoke { get { lock (key) return own ? string.Join("\n", turn) : ""; } }
  public void Alone() { lock (key) own = false; }
  /// <summary>What a helper takes with it: the words said so far, so that what the user asked for needs no yes there either. What waits for a yes stays here.</summary>
  public Conversation Lend() {
    var c = new Conversation { Now = Now }; lock (key) { c.said.AddRange(said); c.turn.AddRange(turn); c.own = own; c.replied = replied; } return c;
  }
  bool own;
  string? asked, replied; Held? held;
  public Func<DateTime> Now = () => DateTime.UtcNow;

  /// <summary>A sentence of theirs. fresh = it opens a new turn, not an addition to the one that is going.</summary>
  public void Said(string s, bool fresh) {
    lock (key) {
      if (fresh) { turn.Clear(); replied = asked; asked = null; }
      own = true; turn.Add(s); said.Add((s, Now())); if (said.Count > 60) said.RemoveAt(0);
    }
  }
  /// <summary>How his own turn ended: with a question, their next word may be the answer to it.</summary>
  public void Ended(string text) { lock (key) asked = Asks(text); }
  List<string> Lately() { var from = Now().AddMinutes(-30); return said.Where(x => x.at > from).Select(x => x.text).ToList(); }

  /// <summary>A yes belongs to what waited for it: the very same action goes through at once, another wording of it only when Claude says that this is the one they approved. It is good for one action, for a quarter of an hour.</summary>
  public bool Allowed(Gate g, string what, bool confirmed, string quote) {
    lock (key) {
      if (Gate.Agreed(g, turn, replied, quote, Lately()) == Stand.Asks) return true;
      if (held is { } h && said.Count > 0) {
        var (last, at) = said[said.Count - 1];
        if (at > h.At && at - h.At < TimeSpan.FromMinutes(15) && Gate.Yes(last) && (confirmed || what.Length > 0 && what == h.What)) { held = null; return true; }
      }
      held = new(what, Now()); return false;
    }
  }
  public string Ask(Gate g, string how) {
    lock (key) {
      var waits = Gate.Agreed(g, turn, null, "", Lately()) == Stand.Waits;
      return $"CONFIRM needed for {g.Word}: " + (waits ? "they said to wait for them here. Finish everything around it, then ask" : "ask the user") + $" in one short question that says exactly what will happen, then retry {how}with confirmed=true"
        + (waits || g == Gate.Wide ? "" : ". If they have already asked for it, do not ask again: retry with asked=<their own sentence, copied exactly>");
    }
  }

  // ---- how a turn ended: with a question, or with a promise
  public static string? Asks(string s) {
    var all = Regex.Split(s, @"(?<=[.!?\n])\s*").Where(x => x.Trim().Length > 0).ToList(); var end = all.Skip(Math.Max(0, all.Count - 2)).ToList();
    return end.Any(x => x.Contains('?')) ? string.Join(" ", end) : null;
  }
  /// <summary>"I am checking…" as the last word, with nothing being checked: something was announced and never done.</summary>
  public static bool Promises(string s) {
    var last = s.Split('.', '!', '?', '\n').Select(x => x.Trim()).LastOrDefault(x => x.Length > 0) ?? "";
    return !s.EndsWith("?", StringComparison.Ordinal) && last.Length < 60 && Regex.IsMatch(last, @"^(רגע,? |שנייה,? |עכשיו |אז )?(אני )?(בודקת?|ממשיך|ממשיכה|מחפשת?|פותחת?|מריצה?|מתחילה?|עוברת?|מנסה|מתקנת?|מכינה?|אבדוק|אמשיך|אנסה|אריץ)( |$|…)");
  }
}
