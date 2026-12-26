// `page`: work inside the pages of the user's browser, and how the rest of Claudi reaches it.
using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;

namespace Claudi;

public sealed partial class Tools {
  /// <summary>The user's browser from the inside. Null where there is none to reach.</summary>
  public Page? Pages { get; set; }
  static Dictionary<string, object?> Many(object item) => new() { ["type"] = "array", ["items"] = item };
  static IEnumerable<object> Inside() => [
    Tool("page", "Work inside the pages of the user's Chrome or Edge without the mouse, in milliseconds: the whole page as data, clicks, typing, several pages at once, and what the eye does not see. Write tab first: \"front\" = the page in front of the user; words from the title or address = another open tab, which stays in the background; a new short name = a tab of your own in the background, signed in to whatever the user is, begun with goto (several names at once = several pages at once), kept by its name from one answer to the next, and put away by itself after a while without use. Without steps it only reads. Steps run in order, each waits by itself for its target and lets the page settle, and the result is the page afterwards; so write the whole flow in one call. Targets: id from a result, or text (the words on the button, field or link; several wordings with |), selector when nothing else fits; in = words of the part of the page to look in. Steps by do: goto {url}; back; reload; click {target}; fill {target, value, enter?}; select {target, value}; check {target, on}; press {key}; scroll {to: top|bottom|up|down|words}; wait {text, seconds?} only for something slow; api {url, method?, body?, pick?, max?} reads a data request of this site directly, pick = an expression over the answer d; upload {target, files: [full paths]}; dialog {accept, value?}; show (bring the tab to the front); close (your own tab). Besides steps: find (words, with |), whole, inside (hidden and disabled controls and why, limits, addresses no menu leads to, data requests, errors), js (an expression that only reads the page), image, confirmed.",
      ("tab", Of("string")),
      ("steps", Many(new Dictionary<string, object?> { ["type"] = "object", ["required"] = new[] { "do" }, ["properties"] = new Dictionary<string, object?> {
        ["do"] = new Dictionary<string, object?> { ["type"] = "string", ["enum"] = new[] { "goto", "back", "reload", "click", "fill", "select", "check", "press", "scroll", "wait", "api", "upload", "dialog", "show", "close" } },
        ["id"] = Of("integer"), ["text"] = Of("string"), ["selector"] = Of("string"), ["in"] = Of("string"), ["value"] = Of("string"), ["url"] = Of("string"), ["enter"] = Of("boolean"), ["on"] = Of("boolean"), ["key"] = Of("string"), ["to"] = Of("string"), ["seconds"] = Of("number"),
        ["method"] = Of("string"), ["body"] = Of("string"), ["pick"] = Of("string"), ["max"] = Of("integer"), ["files"] = Many(Of("string")), ["accept"] = Of("boolean") } })),
      ("find", Of("string")), ("whole", Of("boolean")), ("inside", Of("boolean")), ("js", Of("string")), ("image", Of("boolean")), ("confirmed", Of("boolean")), ("asked", Of("string", Asked)))];
  Task<Reply> Inside(J a, Func<Gate, string, string?> ask, CancellationToken stop) => Pages?.Do(a, ask, stop, Lane) ?? Task.FromResult(new Reply("no browser can be reached from the inside here; use look and act", null, true));
}
