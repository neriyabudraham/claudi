// Apps: finds a program by the name people use for it, in Hebrew or English.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Linq;
using System.Threading;

namespace Claudi;

public static class Apps {
  static readonly Dictionary<string, string> known = new(StringComparer.OrdinalIgnoreCase) {
    ["פנקס רשימות"] = "notepad", ["פנקס הרשימות"] = "notepad", ["נוטפד"] = "notepad", ["notepad"] = "notepad", ["מחשבון"] = "calc", ["calculator"] = "calc", ["כרום"] = "chrome", ["גוגל כרום"] = "chrome", ["google chrome"] = "chrome", ["אדג׳"] = "msedge", ["אדג'"] = "msedge", ["edge"] = "msedge", ["microsoft edge"] = "msedge", ["פיירפוקס"] = "firefox",
    ["סייר הקבצים"] = "explorer", ["סייר קבצים"] = "explorer", ["קבצים"] = "explorer", ["file explorer"] = "explorer", ["צייר"] = "mspaint", ["paint"] = "mspaint", ["וורד"] = "winword", ["word"] = "winword", ["אקסל"] = "excel", ["פאוורפוינט"] = "powerpnt", ["powerpoint"] = "powerpnt", ["אאוטלוק"] = "outlook",
    ["הגדרות"] = "ms-settings:", ["settings"] = "ms-settings:", ["לוח הבקרה"] = "control", ["לוח בקרה"] = "control", ["control panel"] = "control", ["מנהל המשימות"] = "taskmgr", ["task manager"] = "taskmgr", ["טרמינל"] = "wt", ["terminal"] = "wt", ["powershell"] = "powershell", ["וואטסאפ"] = "WhatsApp", ["ווטסאפ"] = "WhatsApp", ["טלגרם"] = "Telegram", ["ספוטיפיי"] = "Spotify", ["זום"] = "Zoom",
  };
  public static string? Known(string name) => known.TryGetValue(name.Trim(), out var v) ? v : null;
  static List<KeyValuePair<string, string>> menu = []; static DateTime at;
  /// <summary>Everything in the Start menu: the name and what opens it.</summary>
  static List<KeyValuePair<string, string>> Menu() {
    if ((DateTime.UtcNow - at).TotalMinutes < 5 && menu.Count > 0) return menu; var l = new List<KeyValuePair<string, string>>();
    var t = new Thread(() => { try { dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!; foreach (var i in shell.NameSpace("shell:AppsFolder").Items()) l.Add(new((string)i.Name, (string)i.Path)); } catch (Exception e) when (e is System.Runtime.InteropServices.COMException or Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { Log.Write("start menu: " + e.GetType().Name); } }) { IsBackground = true };
    t.SetApartmentState(ApartmentState.STA); t.Start(); if (!t.Join(5000)) return menu; at = DateTime.UtcNow; return menu = l;
  }
  static bool Run(string file, string args = "") { try { using (Process.Start(new ProcessStartInfo(file, args) { UseShellExecute = true })) { } return true; } catch (Win32Exception) { return false; } }
  public static bool Start(string name, string? also, out List<string> near) {
    near = []; if (also != null && Run(also)) return true;
    var all = Menu(); foreach (var w in new[] { name, also }.OfType<string>()) {
      var hit = all.FirstOrDefault(a => string.Equals(a.Key, w, StringComparison.OrdinalIgnoreCase)); if (hit.Value == null) hit = all.Where(a => a.Key.StartsWith(w, StringComparison.OrdinalIgnoreCase)).OrderBy(a => a.Key.Length).FirstOrDefault();
      if (hit.Value == null) { var some = all.Where(a => a.Key.IndexOf(w, StringComparison.OrdinalIgnoreCase) >= 0 && a.Key.IndexOf("uninstall", StringComparison.OrdinalIgnoreCase) < 0).ToList(); if (some.Count == 1) hit = some[0]; else near.AddRange(some.Take(6).Select(a => a.Key)); }
      if (hit.Value != null) return Run("explorer.exe", "\"shell:AppsFolder\\" + hit.Value + "\"");
    }
    return false;
  }
}
