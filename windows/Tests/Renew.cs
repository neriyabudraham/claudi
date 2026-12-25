// A new version of Claudi itself: who may bring it, what is refused, and the files that change places.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

static partial class Tests {
  static async Task Renew(string home) {
    static string Hash(byte[] b) => string.Concat(SHA256.HashData(b).Select(x => x.ToString("x2")));
    const string at = "https://claudi.botomat.co.il/windows/Claudi-1.3.exe";
    using var ours = ECDsa.Create(ECCurve.NamedCurves.nistP256); using var other = ECDsa.Create(ECCurve.NamedCurves.nistP256); var q = ours.ExportParameters(false).Q; var key = Convert.ToBase64String([.. q.X!, .. q.Y!]);
    var exe = new byte[50_000]; new Random(7).NextBytes(exe); var files = new Dictionary<string, byte[]> { ["Claudi-1.3.exe"] = exe };
    string Signed(ECDsa by, string news) { var b = Encoding.UTF8.GetBytes(news); return "{\"news\":\"" + Convert.ToBase64String(b) + "\",\"sign\":\"" + Convert.ToBase64String(by.SignData(b, HashAlgorithmName.SHA256)) + "\"}"; }
    string Text(string version = "1.3", int build = 9, string url = at, string? hash = null, long? size = null) => "{\"version\":\"" + version + "\",\"build\":" + build + ",\"url\":\"" + url + "\",\"size\":" + (size ?? exe.Length) + ",\"sha256\":\"" + (hash ?? Hash(exe)) + "\",\"what\":\"מהיר יותר\"}";
    var line = new Line(files); Update New(int build = 5) => new(build, key, line); void Put(string s) => files["latest.json"] = Encoding.UTF8.GetBytes(s);
    async Task<string> Try(int build = 5) { try { return await New(build).Look() is { } n ? n.Version + "/" + n.Build : "last"; } catch (InvalidDataException) { return "refused"; } catch (Exception e) { return e.GetType().Name; } }

    Is(await Try() == "HttpRequestException", "no news at all is not «the last version»");
    Put(Signed(ours, Text())); Is(await Try() == "1.3/9", "a newer version"); Is(await Try(9) == "last" && await Try(10) == "last", "never the same one and never an older one");
    Put(Signed(other, Text())); Is(await Try() == "refused", "signed by another key"); Put(Signed(ours, Text()).Replace("\"sign\":\"", "\"sign\":\"AAAA")); Is(await Try() == "refused", "a broken signature");
    var a = Signed(ours, Text()); var b = Signed(ours, Text(build: 10)); Put(a.Substring(0, a.IndexOf("\",\"sign", StringComparison.Ordinal)) + b.Substring(b.IndexOf("\",\"sign", StringComparison.Ordinal))); Is(await Try() == "refused", "the signature of other news");
    foreach (var s in new[] { "", "{}", "[]", "<html>", "{\"news\":\"%\",\"sign\":\"%\"}", "{\"news\":1}" }) { Put(s); var r = await Try(); Is(r is "refused" or "FormatException", "junk «" + s + "»: " + r); }
    foreach (var u in new[] { "http://claudi.botomat.co.il/windows/a.exe", "https://claudi.botomat.co.il/a.exe", "https://claudi.botomat.co.il/windows/../a.exe", "https://claudi.botomat.co.il.example.com/windows/a.exe", "https://a" + "@claudi.botomat.co.il/windows/a.exe", "https://claudi.botomat.co.il:444/windows/a.exe", "https://github.com/example/claudi/releases/download/v1/a.exe", "file:///c:/windows/a.exe", "" }) { Put(Signed(ours, Text(url: u))); Is(await Try() == "refused", "from «" + u + "»"); }
    Put(Signed(ours, Text(url: "https://github.com/neriyabudraham/claudi/releases/download/v1.3/Claudi.exe"))); Is(await Try() == "1.3/9", "from the releases of the project");
    foreach (var s in new[] { Text("1.3.1"), Text("a"), Text(build: 0), Text(hash: "00"), Text(size: 3) }) { Put(Signed(ours, s)); Is(await Try() == "refused", "makes no sense: " + s); }

    var dir = Directory.CreateDirectory(Path.Combine(home, "programs", "Claudi")).FullName; var me = Path.Combine(dir, "Claudi.exe"); File.WriteAllText(me, "one"); var to = Swap.New(me);
    Put(Signed(ours, Text())); var news = (await New().Look())!; Is(await New().Fetch(news, to, _ => { }) == null && File.ReadAllBytes(to).SequenceEqual(exe) && File.ReadAllText(me) == "one", "the new file waits beside the old one");
    Is((await New().Fetch(new News(news.Version, news.Build, news.Url, news.Size, Hash([1]), news.What), to, _ => { }))?.Contains("לא זהה") == true && !File.Exists(to), "another file than the signed one is not kept");
    using (var stop = new CancellationTokenSource()) { stop.Cancel(); Is((await New().Fetch(news, to, _ => { }, stop.Token))?.StartsWith("עצרתי") == true && !File.Exists(to), "stopped"); }

    string Files() => string.Join(" ", Directory.GetFiles(dir).Select(f => Path.GetFileName(f) + "=" + File.ReadAllText(f)).OrderBy(x => x, StringComparer.Ordinal));
    File.WriteAllText(to, "two"); Swap.In(me); Is(Files() == "Claudi.exe=two Claudi.old.exe=one", "in its place: " + Files()); Swap.Back(me); Is(Files() == "Claudi.bad.exe=two Claudi.exe=one", "and back: " + Files()); var all = Swap.Tidy(me); Is(all && Files() == "Claudi.exe=one", "tidy: " + Files());
    var failed = false; try { Swap.In(me); } catch (IOException) { failed = true; } Is(failed && Files() == "Claudi.exe=one", "no new file: the old one stays: " + Files()); failed = false; try { Swap.Back(me); } catch (IOException) { failed = true; } Is(failed && Files() == "Claudi.exe=one", "nothing to go back to: " + Files());

    foreach (var s in new[] { "תעדכן את עצמך", "קלודי, תתעדכן", "היי קלודי תעדכן את עצמך", "תעדכן גרסה", "תעדכן לי את קלודי", "תשדרג את עצמך", "תתקין את העדכון", "תעדכן את הגרסה", "תתעדכן לגרסה החדשה", "update yourself", "Update yourself." }) Is(Update.Asked(s) == Update.Word.Go, "to update: " + s);
    foreach (var s in new[] { "יש עדכון?", "תבדוק אם יש גרסה חדשה", "קלודי, יש לך עדכון?", "check for updates" }) Is(Update.Asked(s) == Update.Word.Look, "to look: " + s);
    foreach (var s in new[] { "תעדכן את הגרסה במסמך", "תעדכן את הלקוח", "תעדכן את כרום", "תעדכן אותי", "מה חדש", "תעדכן את עצמך מחר ואז תשלח מייל", "יש גרסה חדשה לכרום?", "", "קלודי" }) Is(Update.Asked(s) == Update.Word.None, "not about Claudi: " + s);
  }
}
