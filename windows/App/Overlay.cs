// Overlay: the character that floats on the screen, and the card with the words above it.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Diagnostics;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using Rect = System.Drawing.Rectangle;

namespace Claudi;

public abstract class Glass : Window {
  public IntPtr Handle { get; private set; }
  bool active;
  protected Glass(string name) {
    WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true; ShowInTaskbar = false; ShowActivated = false; ResizeMode = ResizeMode.NoResize; Title = name; WindowStartupLocation = WindowStartupLocation.Manual; Left = Top = -4000;
    SourceInitialized += (_, _) => { Handle = new WindowInteropHelper(this).Handle; Win.Dress(Handle, false); };
  }
  /// <summary>Whether the window takes the keyboard. Claudi's windows do not, except while something is being written.</summary>
  public void Keyboard(bool on) { if (active == on || Handle == IntPtr.Zero) return; active = on; Win.Dress(Handle, on); }
  /// <summary>Lets the mouse through while Claudi itself is clicking.</summary>
  public void Pass(bool on) { if (Handle != IntPtr.Zero) Win.Pass(Handle, on); }
  public Rect Place => Win.Outer(Handle);
  protected static Rect Desk(Rect r) => Forms.Screen.FromRectangle(r).WorkingArea;
}

/// <summary>The character: it can be dragged anywhere, and a press opens the card.</summary>
public sealed class Ball : Glass {
  public readonly Body Body = new(); readonly Store store; public event Action? Pressed, Menu, Moved;
  System.Drawing.Point down, from; bool held, moved; readonly DispatcherTimer eyes;
  public Ball(Store store) : base("קלודי") {
    this.store = store; Width = Height = 132; Content = Body; Cursor = Cursors.Hand; AutomationProperties.SetName(this, "קלודי");
    MouseLeftButtonDown += (_, e) => { down = Win.Cursor; from = Place.Location; held = CaptureMouse(); moved = false; e.Handled = true; };
    MouseMove += (_, _) => { if (!held) return; var p = Win.Cursor; int x = p.X - down.X, y = p.Y - down.Y; if (!moved && x * x + y * y < 36) return; moved = true; Win.Put(Handle, from.X + x, from.Y + y); Moved?.Invoke(); };
    MouseLeftButtonUp += (_, _) => { if (!held) return; held = false; ReleaseMouseCapture(); if (moved) { Keep(); Moved?.Invoke(); } else Pressed?.Invoke(); }; LostMouseCapture += (_, _) => held = false;
    MouseRightButtonUp += (_, _) => Menu?.Invoke();
    eyes = new() { Interval = TimeSpan.FromMilliseconds(140) }; eyes.Tick += (_, _) => { var r = Place; var c = Win.Cursor; double x = (c.X - r.X - r.Width / 2) / 620.0, y = (r.Y + r.Height / 2 - c.Y) / 460.0; Body.Gaze = new(Math.Max(-1, Math.Min(1, x)), Math.Max(-1, Math.Min(1, y))); };
    Loaded += (_, _) => { Home(); eyes.Start(); }; Microsoft.Win32.SystemEvents.DisplaySettingsChanged += (_, _) => Dispatcher.BeginInvoke(new Action(() => { Keep(); Moved?.Invoke(); }));
  }
  void Home() { double x = store.Number("ball_x", double.NaN), y = store.Number("ball_y", double.NaN); var r = Place; var d = Forms.Screen.PrimaryScreen.WorkingArea; if (double.IsNaN(x) || double.IsNaN(y)) { x = d.Right - r.Width - 18; y = d.Bottom - r.Height - 10; } Win.Put(Handle, (int)x, (int)y); Keep(); }
  /// <summary>Always whole on a screen, and remembered.</summary>
  void Keep() { var r = Place; var d = Desk(r); int x = Math.Max(d.Left, Math.Min(d.Right - r.Width, r.X)), y = Math.Max(d.Top, Math.Min(d.Bottom - r.Height, r.Y)); if (x != r.X || y != r.Y) Win.Put(Handle, x, y); store.Set("ball_x", x); store.Set("ball_y", y); }
}

/// <summary>What was asked, what is happening, the answer, and a line to write in.</summary>
public sealed class Card : Glass {
  public event Action<string>? Said; public event Action? Halt, Gone, Typing; public readonly TextBox Box; readonly TextBlock asked, status, hint; readonly TextBox answer; readonly StackPanel choices; readonly Grid row; readonly Button stop, send; readonly Ball ball; readonly DispatcherTimer away; readonly Border shell; readonly Grid line;
  IntPtr before; bool busy, live; /// <summary>Somebody is being listened to: the card stays.</summary>
  public bool Hold;
  public Card(Ball ball, FontFamily font) : base("קלודי, שיחה") {
    this.ball = ball; Width = 404; SizeToContent = SizeToContent.Height; FlowDirection = FlowDirection.RightToLeft; FontFamily = font; Foreground = Look.Ink; FontSize = 15.5; Resources = Look.Styles(); UseLayoutRounding = true; TextOptions.SetTextFormattingMode(this, TextFormattingMode.Ideal);
    asked = new() { Foreground = Look.Dim, FontSize = 14, TextWrapping = TextWrapping.Wrap, MaxHeight = 60, TextTrimming = TextTrimming.CharacterEllipsis, Margin = new(0, 0, 0, 8), Visibility = Visibility.Collapsed };
    answer = new() { IsReadOnly = true, IsTabStop = false, MaxHeight = 330, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Padding = new(0, 0, 4, 0), Visibility = Visibility.Collapsed }; TextBlock.SetLineHeight(answer, 23); AutomationProperties.SetName(answer, "התשובה של קלודי"); AutomationProperties.SetLiveSetting(answer, AutomationLiveSetting.Polite);
    status = new() { Foreground = Look.Dim, FontSize = 14, VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap }; AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
    stop = Look.Button("עצירה", false, () => Halt?.Invoke()); line = new() { Margin = new(0, 8, 0, 0), Visibility = Visibility.Collapsed }; line.ColumnDefinitions.Add(new()); line.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); Grid.SetColumn(stop, 1); line.Children.Add(status); line.Children.Add(stop);
    choices = new() { Margin = new(0, 10, 0, 0), Visibility = Visibility.Collapsed };
    Box = new() { AcceptsReturn = true, MaxHeight = 120, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new(14, 11, 10, 11), VerticalContentAlignment = VerticalAlignment.Center }; AutomationProperties.SetName(Box, "מה לעשות?");
    hint = new() { Text = "מה לעשות?", Foreground = Look.Dim, IsHitTestVisible = false, VerticalAlignment = VerticalAlignment.Center, Margin = new(17, 0, 0, 0) }; Box.TextChanged += (_, _) => { hint.Visibility = Box.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed; if (Box.Text.Length > 0) Typing?.Invoke(); };
    send = Look.Button("שליחה", true, Send); row = new() { Margin = new(0, 12, 0, 0), Visibility = Visibility.Collapsed }; row.ColumnDefinitions.Add(new()); row.ColumnDefinitions.Add(new() { Width = GridLength.Auto });
    var pill = new Border { Background = Look.Weak, CornerRadius = new(12), MinHeight = 44, Margin = new(0, 0, 0, 0), BorderThickness = new(1), BorderBrush = Look.Line, Child = new Grid { Children = { hint, Box } } }; send.Margin = new(8, 0, 0, 0); Grid.SetColumn(send, 1); row.Children.Add(pill); row.Children.Add(send);
    var all = new StackPanel(); foreach (var x in new UIElement[] { asked, answer, line, choices, row }) all.Children.Add(x);
    shell = new() { Background = Look.Night, BorderBrush = Look.Line, BorderThickness = new(1), CornerRadius = new(18), Padding = new(18, 16, 18, 16), Margin = new(12), Child = all, Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 18, ShadowDepth = 3, Opacity = 0.45, Direction = 270 } }; Content = shell;
    Box.PreviewKeyDown += (_, e) => { if (e.Key == Key.Enter && (System.Windows.Input.Keyboard.Modifiers & ModifierKeys.Shift) == 0) { e.Handled = true; Send(); } };
    PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; Close(true); } }; Deactivated += (_, _) => { if (row.Visibility == Visibility.Visible) { Ready(false); Later(); } };
    away = new(); away.Tick += (_, _) => { if (IsMouseOver || row.Visibility == Visibility.Visible || busy || Hold) return; away.Stop(); Close(false); };
    SizeChanged += (_, _) => Stand(); ball.Moved += Stand; Loaded += (_, _) => Stand();
  }
  void Send() { var s = Box.Text.Trim(); if (s.Length == 0) return; Box.Clear(); Ready(false); Back(); Said?.Invoke(s); }
  void Back() { if (before != IntPtr.Zero && Win.Alive(before)) Win.Raise(before); before = IntPtr.Zero; }
  void Ready(bool on) { row.Visibility = on ? Visibility.Visible : Visibility.Collapsed; Keyboard(on); }
  DateTime since = DateTime.UtcNow;
  /// <summary>Nobody touched it for this long, and nothing is written in it.</summary>
  public bool Rested(int seconds) => Box.Text.Length == 0 && !IsMouseOver && DateTime.UtcNow - since > TimeSpan.FromSeconds(seconds);
  void Up() { since = DateTime.UtcNow; away.Stop(); if (!IsVisible) Show(); Stand(); }

  /// <summary>Opens the line to write in, with the keyboard in it.</summary>
  public void Write() { var f = Win.Foreground; if (f != IntPtr.Zero && !Win.Ours(f)) before = f; Up(); Ready(true); Win.Raise(Handle); Activate(); Box.Focus(); System.Windows.Input.Keyboard.Focus(Box); }
  public bool Writing => IsVisible && row.Visibility == Visibility.Visible;
  public void Close(bool back) { away.Stop(); var w = Writing; Ready(false); Hide(); if (back && w) Back(); Gone?.Invoke(); }
  /// <summary>The line to write in is not needed now; the card stays.</summary>
  public void Written() { if (!Writing) return; Box.Clear(); Ready(false); Back(); }
  /// <summary>Goes away by itself: at once when there is nothing in it to read.</summary>
  public void Leave() { if (busy || Writing || choices.Children.Count > 0) return; if (answer.Text.Length == 0) Close(false); else Later(); }
  public void Asked(string s) { live = false; asked.Text = s; asked.Visibility = s.Length > 0 ? Visibility.Visible : Visibility.Collapsed; Answer(""); Offer(); Up(); }
  /// <summary>What is being said right now. With `fresh` the answer before it leaves with the first word.</summary>
  public void Live(string s, bool fresh) { if (fresh && !live) { Asked(s); live = true; return; } asked.Text = s; asked.Visibility = Visibility.Visible; Up(); }
  public void Answer(string s) { answer.Text = s; answer.Visibility = s.Length > 0 ? Visibility.Visible : Visibility.Collapsed; if (s.Length > 0) { answer.ScrollToEnd(); Up(); } }
  public string Shown => answer.Text; public string Heard => asked.Text; public string Doing => status.Text;
  public IReadOnlyList<string> Buttons => choices.Children.OfType<Button>().Select(b => b.Content as string ?? "").ToList();
  public void Status(string s, bool working) { busy = working; status.Text = s; stop.Visibility = working ? Visibility.Visible : Visibility.Collapsed; line.Visibility = s.Length > 0 ? Visibility.Visible : Visibility.Collapsed; if (working) Up(); else if (IsVisible) Later(); }
  internal void Press(string words) => choices.Children.OfType<Button>().First(b => b.Content as string == words).RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent));
  /// <summary>Buttons under the words; none clears them.</summary>
  public void Offer(params (string Text, bool Strong, Action Go)[] all) { choices.Children.Clear(); foreach (var (t, s, g) in all) { var b = Look.Button(t, s, g); b.Margin = new(0, 0, 0, 8); choices.Children.Add(b); } choices.Visibility = all.Length > 0 ? Visibility.Visible : Visibility.Collapsed; if (all.Length > 0) Up(); }
  void Later() { if (busy || choices.Children.Count > 0) return; away.Interval = TimeSpan.FromSeconds(Math.Max(5, Math.Min(20, answer.Text.Length / 14.0))); away.Stop(); away.Start(); }

  /// <summary>Above the character, or below it when there is no room; always whole on the screen.</summary>
  void Stand() {
    if (!IsVisible || Handle == IntPtr.Zero) return; var b = ball.Place; var r = Place; r.Height = (int)Math.Ceiling(ActualHeight * (PresentationSource.FromVisual(this)?.CompositionTarget?.TransformToDevice.M22 ?? 1)); var d = Desk(b); var x = b.X + b.Width / 2 - r.Width / 2; var y = b.Y - r.Height + b.Height / 12; if (y < d.Top) y = b.Bottom - b.Height / 12; if (y + r.Height > d.Bottom) { y = Math.Max(d.Top, d.Bottom - r.Height); x = b.X > d.X + d.Width / 2 ? b.X - r.Width : b.Right; }
    x = Math.Max(d.Left, Math.Min(d.Right - r.Width, x)); if (x != r.X || y != r.Y) Win.Put(Handle, x, y);
  }
}
