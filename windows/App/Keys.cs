// Keys: "ctrl+shift+t" as the keys themselves.
using System.Collections.Generic;

namespace Claudi;

public static class Keys {
  static readonly Dictionary<string, int> by = new() {
    ["ctrl"] = 0x11, ["control"] = 0x11, ["cmd"] = 0x11, ["shift"] = 0x10, ["alt"] = 0x12, ["option"] = 0x12, ["win"] = 0x5B, ["windows"] = 0x5B, ["super"] = 0x5B, ["enter"] = 0x0D, ["return"] = 0x0D, ["tab"] = 0x09, ["space"] = 0x20, ["esc"] = 0x1B, ["escape"] = 0x1B,
    ["backspace"] = 0x08, ["delete"] = 0x2E, ["del"] = 0x2E, ["insert"] = 0x2D, ["ins"] = 0x2D, ["home"] = 0x24, ["end"] = 0x23, ["pageup"] = 0x21, ["pgup"] = 0x21, ["pagedown"] = 0x22, ["pgdn"] = 0x22, ["left"] = 0x25, ["up"] = 0x26, ["right"] = 0x27, ["down"] = 0x28,
    ["menu"] = 0x5D, ["apps"] = 0x5D, ["printscreen"] = 0x2C, ["mute"] = 0xAD, ["volumedown"] = 0xAE, ["volumeup"] = 0xAF, ["next"] = 0xB0, ["previous"] = 0xB1, ["playpause"] = 0xB3, ["play"] = 0xB3, ["plus"] = 0xBB, ["minus"] = 0xBD,
    ["="] = 0xBB, ["+"] = 0xBB, ["-"] = 0xBD, [","] = 0xBC, ["."] = 0xBE, ["/"] = 0xBF, [";"] = 0xBA, ["`"] = 0xC0, ["["] = 0xDB, ["\\"] = 0xDC, ["]"] = 0xDD, ["'"] = 0xDE,
  };
  /// <summary>The keys to hold down, in order, or null when one of the names is unknown.</summary>
  public static List<int>? Of(string s) {
    var l = new List<int>(); s = s.Trim().ToLowerInvariant().Replace(" ", ""); if (s.EndsWith("++", System.StringComparison.Ordinal)) s = s.Substring(0, s.Length - 1) + "plus";
    foreach (var k in s.Split('+')) {
      if (k.Length == 0) return null;
      if (by.TryGetValue(k, out var v)) l.Add(v); else if (k.Length == 1 && (k[0] is >= 'a' and <= 'z' or >= '0' and <= '9')) l.Add(char.ToUpperInvariant(k[0]));
      else if (k[0] == 'f' && int.TryParse(k.Substring(1), out var n) && n is >= 1 and <= 24) l.Add(0x6F + n); else return null;
    }
    return l;
  }
}
