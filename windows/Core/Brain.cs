// Brain: Claude Code as one long conversation. It stays open and warm between requests, takes a new sentence in the middle of work, and comes back by itself when it falls.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace Claudi;

/// <summary>One thing at a time, in the order it came. Everything the brain and the agent know is touched only from here.</summary>
public sealed class Turns {
  readonly Queue<Action> q = new(); bool on;
  public void Post(Action a) { lock (q) { q.Enqueue(a); if (on) return; on = true; } ThreadPool.QueueUserWorkItem(_ => Go()); }
  public void Later(double seconds, Action a) { Timer? t = null; t = new Timer(_ => { Post(a); t?.Dispose(); }, null, Timeout.Infinite, Timeout.Infinite); t.Change((int)(seconds * 1000), Timeout.Infinite); }
  void Go() { while (true) { Action a; lock (q) { if (q.Count == 0) { on = false; return; } a = q.Dequeue(); } try { a(); } catch (Exception e) { Log.Write("turn: " + e); } } }
}

public sealed class Brain(Turns q, string folder) : IBrain {
  /// <summary>How Claude Code is started here. null: it is not installed.</summary>
  public Func<(string File, string[] Before)?> Find = Installed;
  public Func<string> System = () => ""; public Func<string> Model = () => "claude-opus-5-6"; public Func<bool> Working = () => false;
  public string Url = "", Key = ""; public double Silence = 90;
  public event Action<string>? Word, Tool, Trouble, Retry; public event Action? Done, Missing, Broke;

  Child? child; string? config, prompt; int life, tries; bool warming, broken, busy, fresh, stopped, mended, quiet, tidy; long load; readonly List<string> waiting = [];
  string kind = "", said = "", errors = ""; DateTime? until; DateTime last = DateTime.UtcNow, up;
  public bool Bare => false; public bool Busy => busy; public bool Ready => child != null && !warming && !broken;
  const string Lost = "[The line to you fell in the middle of the work and the last answer was lost. The conversation so far is above. Part of the work may already be done, so look if needed, and go on from where you were.]";
  const string Warm = "(warm-up before the user speaks: answer only with the word ok, no tools)";

  public static (string File, string[] Before)? Installed() {
    var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile); var name = Child.Windows ? "claude.exe" : "claude";
    var all = new List<string> { Path.Combine(home, ".local", "bin", name) };
    foreach (var d in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)) if (d.Trim('"', ' ').Length > 0) try { all.Add(Path.Combine(d.Trim('"', ' '), name)); } catch (ArgumentException) { }
    all.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "npm", "node_modules", "@anthropic-ai", "claude-code", "bin", name));
    return all.FirstOrDefault(File.Exists) is { } f ? (f, []) : null;
  }

  // ---- the line
  public void Start() {
    if (child != null) return; broken = false;
    if (Find() is not { } way) { busy = false; waiting.Clear(); Missing?.Invoke(); return; }
    Directory.CreateDirectory(folder); var id = Guid.NewGuid().ToString("n"); config = Path.Combine(folder, id + ".json"); prompt = Path.Combine(folder, id + ".md");
    Store.Put(prompt, System());
    Store.Put(config, Json.Write(new Dictionary<string, object?> { ["mcpServers"] = new Dictionary<string, object?> { ["pc"] = new Dictionary<string, object?> { ["type"] = "http", ["url"] = Url, ["headers"] = new Dictionary<string, object?> { ["Authorization"] = "Bearer " + Key } } } }));
    var model = Model(); var spare = model.Contains("sonnet") ? "claude-haiku-5-5" : "claude-sonnet-5-6";
    string[] args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--model", model, "--fallback-model", spare, "--effort", "low", "--tools", "WebSearch",
      "--strict-mcp-config", "--mcp-config", config, "--allowedTools", "mcp__pc,WebSearch", "--setting-sources", "", "--no-session-persistence", "--system-prompt-file", prompt];
    var me = ++life; errors = ""; var c = new Child(way.File, way.Before.Concat(args), Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), false, new() { ["ENABLE_TOOL_SEARCH"] = "false" });
    c.Out += l => q.Post(() => { if (me == life) Read(l); }); c.Err += l => q.Post(() => { if (me == life && errors.Length < 2000) errors += l + "\n"; }); c.Ended += code => q.Post(() => { if (me == life) Fell(code); });
    try { c.Start(true); } catch (Exception e) when (e is global::System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("brain: " + e.Message); Clean(); Fail(e.Message, "", 0); return; }
    child = c; up = last = DateTime.UtcNow; warming = true; Send(Warm); q.Later(5, () => Watch(me));
  }
  void Clean() { foreach (var f in new[] { config, prompt }) if (f != null) try { File.Delete(f); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } config = prompt = null; }
  void Close() { life++; var c = child; child = null; warming = tidy = false; load = 0; Clean(); if (c != null) { c.CloseInput(); c.Kill(); c.Dispose(); } }
  public void Dispose() { Close(); waiting.Clear(); }
  /// <summary>A new conversation, with today's rules and memory.</summary>
  public void Renew() { Close(); busy = fresh = stopped = false; tries = 0; Start(); }
  bool Send(string text) => child?.Send(Json.Write(new Dictionary<string, object?> { ["type"] = "user", ["message"] = new Dictionary<string, object?> { ["role"] = "user", ["content"] = text } })) ?? false;

  /// <summary>Sums the conversation up while the user is away, once it has grown past this many tokens. A word of theirs in the middle puts it off.</summary>
  public void Pack(int most) {
    if (child == null || warming || tidy || busy || broken || load <= most) return;
    tidy = true; last = DateTime.UtcNow; Log.Write($"brain: he is away, summing up {load / 1000}k");
    Send("/compact Keep it short: what he asked for, what was done and where it stands, names, values and pages still needed, and anything he said about how he wants things. No lists of screen elements and no element ids.");
  }
  public void Say(string text) {
    if (broken) { Close(); broken = false; tries = 0; }
    if (busy) fresh = true; if (tidy && !busy) Interrupt(); busy = true; mended = false; last = DateTime.UtcNow;
    if (child == null) { waiting.Add(text); Start(); } else if (warming) waiting.Add(text); else Send(text);
  }
  public void Stop() {
    if (!busy) return; waiting.Clear(); if (warming || child == null) { End(); return; }
    stopped = true; fresh = false; Interrupt(); var me = life; q.Later(6, () => { if (me == life && stopped) Renew(); });     // it did not even answer that
  }
  void Interrupt() => child?.Send(Json.Write(new Dictionary<string, object?> { ["type"] = "control_request", ["request_id"] = Guid.NewGuid().ToString(), ["request"] = new Dictionary<string, object?> { ["subtype"] = "interrupt" } }));
  void End() { busy = fresh = stopped = false; Done?.Invoke(); }
  /// <summary>What stopped it last.</summary>
  public Reason? Fault { get; private set; }
  void Fail(string text, string kind, int status) { Fault = Why.Find(text, kind, status, until != null); Log.Write($"brain trouble: {Why.Find(text, kind, status, until != null)} {kind} {status}"); busy = fresh = stopped = false; waiting.Clear(); Trouble?.Invoke(Why.Of(text, kind, status, until)); }

  void Fell(int code) {
    Log.Write($"brain ended by itself, code {code}"); var had = busy; var words = errors.Trim(); child?.Dispose(); child = null; warming = tidy = false; load = 0; Clean(); life++; if (had) Broke?.Invoke();
    if (DateTime.UtcNow - up > TimeSpan.FromMinutes(2)) tries = 0;
    if (++tries > 4) { broken = true; if (had) Fail(words.Length > 0 ? words : "Claude Code exited with code " + code, "", 0); return; }
    if (had && waiting.Count == 0) waiting.Add(Lost);
    var me = life; q.Later(Math.Min(20, 0.6 * Math.Pow(1.7, tries)), () => { if (me == life && child == null) Start(); });
  }
  void Watch(int me) {
    if (me != life) return; q.Later(5, () => Watch(me));
    if (!busy && !warming || Working() || (DateTime.UtcNow - last).TotalSeconds < Silence) return;
    Log.Write("brain: silent for too long"); last = DateTime.UtcNow;
    if (warming || mended) { var w = waiting.ToList(); Close(); if (++tries > 4) { broken = true; Fail("timed out", "", 0); return; } Start(); waiting.Clear(); waiting.AddRange(w); if (w.Count == 0 && busy) waiting.Add(Lost); return; }
    Broke?.Invoke(); mended = quiet = true; Interrupt(); Send("[The line to you got stuck and your last answer was lost on the way; the user did not stop you. Part of it may already be done, so look if needed, and go on from where you were.]");
  }

  // ---- what it says
  void Read(string line) {
    if (!Json.TryParse(line, out var j)) return; last = DateTime.UtcNow;
    switch (j["type"].Text) {
      case "system":
        if (j["subtype"].Text == "init") { if (tidy) break; fresh = false; if (!warming && !stopped) busy = true; foreach (var s in j["mcp_servers"].Items) if (s["status"].Text is "failed" or "needs-auth") Log.Write("brain: tools " + s["status"].Text); }
        else if (j["subtype"].Text == "compact_boundary") load = (long)j["compact_metadata"]["post_tokens"].Number;
        else if (j["subtype"].Text == "api_retry") { Log.Write($"brain: retry {j["attempt"].Text} {j["error_status"].Text} {j["error"].Text}"); if (busy && j["attempt"].Int >= 2) Retry?.Invoke(Why.Of("", j["error"].Text, j["error_status"].Int, until)); }
        break;
      case "rate_limit_event": { var r = j["rate_limit_info"]; until = r["status"].Text == "rejected" && r["resetsAt"].Number > 0 ? DateTimeOffset.FromUnixTimeSeconds((long)r["resetsAt"].Number).LocalDateTime : null; break; }
      case "assistant": if (j["error"].Text.Length > 0) { kind = j["error"].Text; said = string.Concat(j["message"]["content"].Items.Select(x => x["text"].Text)); } break;
      case "stream_event": {
        if (warming || stopped || tidy) break; var e = j["event"];
        switch (e["type"].Text) {
          case "message_start": { var u = e["message"]["usage"]; load = (long)(u["input_tokens"].Number + u["cache_read_input_tokens"].Number + u["cache_creation_input_tokens"].Number); } fresh = false; kind = said = ""; busy = true; break;
          case "content_block_delta": if (e["delta"]["type"].Text == "text_delta") Word?.Invoke(e["delta"]["text"].Text); break;
          case "content_block_start": if (e["content_block"]["type"].Text is "tool_use" or "server_tool_use") { Word?.Invoke("\n"); Tool?.Invoke(e["content_block"]["name"].Text.Replace("mcp__pc__", "")); } break;
          case "message_stop": Word?.Invoke("\n"); break;
        }
        break;
      }
      case "result": Result(j); break;
    }
  }
  void Result(J j) {
    if (tidy) { tidy = false; kind = said = ""; Log.Write(busy ? "brain: summing up put off, he is back" : $"brain: summed up, {load / 1000}k"); return; }
    var k = kind; var s = said.Length > 0 ? said : j["result"].Text; kind = said = ""; var wrong = j["is_error"].Yes || k.Length > 0;
    if (warming) {
      warming = false; if (wrong) { broken = true; Fail(s, k, j["api_error_status"].Int); return; }
      tries = 0; Log.Write($"brain ready in {(DateTime.UtcNow - up).TotalSeconds:0.0} s"); foreach (var w in waiting) Send(w); waiting.Clear(); return;
    }
    if (quiet && j["subtype"].Text == "error_during_execution") { quiet = false; return; }        // the end of the answer that got stuck; the next one is on its way
    quiet = false;
    if (stopped) { stopped = false; if (fresh) { var me = life; q.Later(6, () => { if (me == life && fresh) End(); }); return; } End(); return; }
    if (wrong && (s.Length > 0 || k.Length > 0)) { var status = j["api_error_status"].Int; if (Why.Find(s, k, status, until != null) is Reason.Out or Reason.Long or Reason.Model or Reason.Hold or Reason.Org or Reason.Access) broken = true; Fail(s, k, status); return; }
    if (fresh) { var me = life; q.Later(4, () => { if (me == life && fresh) End(); }); return; }       // a sentence that came at the last moment gets its own answer
    End();
  }
}
