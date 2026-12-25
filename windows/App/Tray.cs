// Tray: the small picture next to the clock, and the keys that open Claudi from anywhere.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Windows.Interop;
using Forms = System.Windows.Forms;

namespace Claudi;

public sealed class Tray : IDisposable {
  readonly Forms.NotifyIcon icon; readonly Forms.ContextMenuStrip menu = new() { RightToLeft = Forms.RightToLeft.Yes, ShowImageMargin = false, ShowCheckMargin = true };
  public Tray(Action open) {
    using var s = typeof(Tray).Assembly.GetManifestResourceStream("claudi.ico")!; icon = new() { Icon = new Icon(s, Forms.SystemInformation.SmallIconSize), Text = "קלודי", ContextMenuStrip = menu, Visible = true }; menu.HandleCreated += (_, _) => Win.Dress(menu.Handle, true); icon.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) open(); };
  }
  /// <summary>Asked each time the menu opens, so that it always shows what is true now.</summary>
  public Func<IEnumerable<Item>> Items { set => menu.Opening += (_, e) => { menu.Items.Clear(); Fill(menu.Items, value()); e.Cancel = menu.Items.Count == 0; }; }
  public sealed class Item(string text, Action? go = null, bool on = false, IEnumerable<Item>? more = null) { public readonly string Text = text; public string Key = ""; public readonly Action? Go = go; public readonly bool On = on; public readonly IEnumerable<Item>? More = more; }
  static void Fill(Forms.ToolStripItemCollection to, IEnumerable<Item> all) {
    foreach (var i in all) {
      if (i.Text == "-") { to.Add(new Forms.ToolStripSeparator()); continue; }
      var m = new Forms.ToolStripMenuItem(i.Text) { Checked = i.On, Enabled = i.Go != null || i.More != null, ShortcutKeyDisplayString = i.Key }; if (i.Go is { } go) m.Click += (_, _) => go(); if (i.More != null) { Fill(m.DropDownItems, i.More); m.DropDown.RightToLeft = Forms.RightToLeft.Yes; } to.Add(m);
    }
  }
  public void Open() => menu.Show(Forms.Cursor.Position);
  public void Dispose() { icon.Visible = false; icon.Dispose(); menu.Dispose(); }
}

/// <summary>Keys that work in every program.</summary>
public sealed class Hotkey : IDisposable {
  readonly HwndSource at; const int Id = 0xC1A; public string Name { get; } = "";
  public Hotkey(Action pressed) {
    at = new(new HwndSourceParameters("Claudi keys") { ParentWindow = new IntPtr(-3), WindowStyle = 0 }); at.AddHook((IntPtr h, int m, IntPtr w, IntPtr l, ref bool done) => { if (m == 0x0312 && w.ToInt32() == Id) { done = true; pressed(); } return IntPtr.Zero; });
    foreach (var (n, mod, key) in new[] { ("Ctrl+Alt+Space", 3u, 0x20u), ("Ctrl+Shift+Space", 6u, 0x20u), ("Ctrl+Alt+K", 3u, 0x4Bu) }) if (Win.RegisterHotKey(at.Handle, Id, mod | 0x4000, key)) { Name = n; break; }
    if (Name.Length == 0) Log.Write("no free keys");
  }
  public void Dispose() { Win.UnregisterHotKey(at.Handle, Id); at.Dispose(); }
}
