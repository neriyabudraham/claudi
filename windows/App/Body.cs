// Body: Claudi's soft orange shape. Clay in soft light; it breathes, looks around, listens and works.
using System;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;
using System.Windows.Threading;

namespace Claudi;

public enum Mood { Asleep, Ready, Listening, Thinking, Acting, Speaking, Trouble }

public sealed class Body : Grid {
  Mood mood = Mood.Ready;
  public Mood Mood { get => mood; set { if (mood == value) return; mood = value; kick = value is Mood.Listening or Mood.Trouble ? 1 : kick; Wake(); } }
  /// <summary>How loud it speaks right now, 0 to 1.</summary>
  public double Voice;
  /// <summary>Where it looks, from -1 to 1 on each side.</summary>
  public Point Gaze;
  /// <summary>The system asked for no motion.</summary>
  public static bool Calm => !SystemParameters.ClientAreaAnimation;
  double awake = 1, v, spin, spinV, gx, gy, kick, open = 1, blink, blinkAt = 3, last; readonly Stopwatch clock = Stopwatch.StartNew(); readonly DispatcherTimer beat; readonly Random dice = new();

  // ---- the shape
  static float[] at = [], nor = []; static int[] tri = [];
  static double front;
  static byte[] Piece(string name) { using var s = typeof(Body).Assembly.GetManifestResourceStream(name)!; using var m = new MemoryStream(); s.CopyTo(m); return m.ToArray(); }
  static void Load() {
    if (tri.Length > 0) return; var b = Piece("body.bin"); int nv = BitConverter.ToUInt16(b, 4), ni = (int)BitConverter.ToUInt32(b, 8); var k = BitConverter.ToSingle(b, 12) / 32767f; var p = 16;
    at = new float[nv * 3]; nor = new float[nv * 3]; var t = new int[ni];
    for (var i = 0; i < nv; i++, p += 8) for (var j = 0; j < 3; j++) at[i * 3 + j] = BitConverter.ToInt16(b, p + j * 2) * k;
    for (var i = 0; i < nv; i++, p += 4) for (var j = 0; j < 3; j++) nor[i * 3 + j] = (sbyte)b[p + j] / 127f;
    for (var i = 0; i < ni; i++, p += 2) t[i] = BitConverter.ToUInt16(b, p);
    for (var i = 0; i < nv; i++) if (Math.Abs(Math.Abs(at[i * 3]) - 0.15) < 0.03 && Math.Abs(at[i * 3 + 1] - 0.05) < 0.03) front = Math.Max(front, at[i * 3 + 2]);
    tri = t;
  }

  // ---- the light, painted once: the colour of the clay for every direction a point can face
  static Vector3D V(double x, double y, double z) => new(x, y, z);
  static Vector3D Unit(double x, double y, double z) { var a = V(x, y, z); a.Normalize(); return a; }
  static double Mix(double a, double b, double k) => a + (b - a) * k;
  static Vector3D Mix(Vector3D a, Vector3D b, double k) => a + (b - a) * k;
  static double Smooth(double a, double b, double x) { x = Math.Max(0, Math.Min(1, (x - a) / (b - a))); return x * x * (3 - 2 * x); }
  static Vector3D By(Vector3D a, Vector3D b) => V(a.X * b.X, a.Y * b.Y, a.Z * b.Z);
  static readonly Vector3D window = Unit(-0.52, 0.66, 0.55);
  static Vector3D Sky(Vector3D d, double blur) {
    double h = d.Y, k = Mix(0.08, 0.9, blur); var c = Mix(Mix(V(0.214, 0.107, 0.095), V(0.570, 0.507, 0.507), Smooth(-1, k * 0.3, h)), V(1, 1, 1), Smooth(-k * 0.3, 1, h));
    var s = 0.55 * Math.Pow(Math.Max(Vector3D.DotProduct(d, window), 0), Mix(60, 3, blur)) * Mix(1, 0.25, blur); return c + V(s, s, s);
  }
  static double Shine(Vector3D m, Vector3D e, Vector3D l, double a) { var h = e + l; h.Normalize(); double d = Math.Max(Vector3D.DotProduct(m, h), 0), a2 = a * a, q = d * d * (a2 - 1) + 1; return a2 / (Math.PI * q * q); }
  static byte Screen(double c) { c = Math.Max(0, c); c = c <= 0.0031308 ? c * 12.92 : 1.055 * Math.Pow(c, 1 / 2.4) - 0.055; return (byte)Math.Round(Math.Min(1, c) * 255); }
  static BitmapSource? clay;
  static BitmapSource Clay() {
    if (clay != null) return clay; const int n = 256; var px = new byte[n * n * 4]; Vector3D paint = V(0.80, 0.40, 0.275), e = V(0, 0, 1), a = Unit(-2.4, 3.2, 4), b = Unit(3, -1, -2.5), key = V(1, 0.89, 0.75) * 0.80, rim = V(1, 0.45, 0.32) * 0.46; const double rough = 0.62, coat = 0.22;
    for (var j = 0; j < n; j++) for (var i = 0; i < n; i++) {
      double x = (i + 0.5) / n * 2 - 1, y = 1 - (j + 0.5) / n * 2, l = x * x + y * y; if (l > 1) { l = Math.Sqrt(l); x /= l; y /= l; l = 1; } var m = Unit(x, y, Math.Sqrt(Math.Max(0, 1 - l))); var r = m * (2 * m.Z) - e;
      double up = Math.Max(Vector3D.DotProduct(m, a), 0), back = Math.Max(Vector3D.DotProduct(m, b), 0), graze = Math.Pow(1 - Math.Max(m.Z, 0), 5), f = 0.04 + 0.96 * graze * (1 - rough), g = coat * (0.04 + 0.96 * graze);
      var c = By(paint, Sky(m, 1) * 0.86 + key * up + rim * back); c += Sky(r, rough) * (f * 0.9) + key * (up * Shine(m, e, a, rough * rough) * 0.05);
      c = c * (1 - g) + Sky(r, 0.3) * g + key * (up * Shine(m, e, a, 0.09) * coat * 0.045) + rim * (back * graze * 0.6);
      var p = (j * n + i) * 4; px[p] = Screen(c.Z); px[p + 1] = Screen(c.Y); px[p + 2] = Screen(c.X); px[p + 3] = 255;
    }
    clay = BitmapSource.Create(n, n, 96, 96, PixelFormats.Bgra32, null, px, n * 4); clay.Freeze(); return clay;
  }

  // ---- the parts
  readonly MeshGeometry3D mesh; readonly AmbientLight light = new(Colors.White);
  readonly AxisAngleRotation3D turn = new(V(0, 0, 1), 0), tiltX = new(V(1, 0, 0), 0), tiltY = new(V(0, 1, 0), 0), tiltZ = new(V(0, 0, 1), 0); readonly ScaleTransform3D size = new(); readonly TranslateTransform3D lift = new(), look = new();
  readonly ScaleTransform3D lidL = new(1, 1, 1), lidR = new(1, 1, 1), lips = new(1, 0.01, 0.3); readonly GeometryModel3D mouth; readonly Model3DGroup face = new(); readonly System.Windows.Shapes.Ellipse shadow;
  static MeshGeometry3D Ball(double r, int n) {
    var g = new MeshGeometry3D(); for (var i = 0; i <= n; i++) for (var j = 0; j <= n * 2; j++) { double a = Math.PI * i / n, b = Math.PI * j / n; var d = V(Math.Sin(a) * Math.Cos(b), Math.Cos(a), Math.Sin(a) * Math.Sin(b)); g.Positions.Add((Point3D)(d * r)); g.Normals.Add(d); }
    var w = n * 2 + 1; for (var i = 0; i < n; i++) for (var j = 0; j < n * 2; j++) { int p = i * w + j, q = p + w; foreach (var k in new[] { p, p + 1, q, q, p + 1, q + 1 }) g.TriangleIndices.Add(k); }
    g.Freeze(); return g;
  }
  static Material Flat(double r, double g, double b) { var m = new DiffuseMaterial(new SolidColorBrush(Color.FromRgb(Screen(r), Screen(g), Screen(b)))); m.Freeze(); return m; }
  static Transform3D All(params Transform3D[] t) { var g = new Transform3DGroup(); foreach (var x in t) g.Children.Add(x); return g; }

  public Body() {
    Load(); var ps = new Point3DCollection(at.Length / 3); var ns = new Vector3DCollection(nor.Length / 3); for (var i = 0; i < at.Length; i += 3) { ps.Add(new(at[i], at[i + 1], at[i + 2])); ns.Add(V(nor[i], nor[i + 1], nor[i + 2])); }
    ps.Freeze(); ns.Freeze(); var ix = new Int32Collection(tri); ix.Freeze(); mesh = new() { Positions = ps, Normals = ns, TriangleIndices = ix }; Shade(true);
    var brush = new ImageBrush(Clay()) { ViewportUnits = BrushMappingMode.Absolute, Viewport = new(0, 0, 1, 1), TileMode = TileMode.None, Stretch = Stretch.Fill }; RenderOptions.SetBitmapScalingMode(brush, BitmapScalingMode.HighQuality); brush.Freeze();
    var skin = new DiffuseMaterial(brush); skin.Freeze(); var petals = new GeometryModel3D(mesh, skin) { Transform = new RotateTransform3D(turn) };
    var ink = Flat(0.12 * 0.12, 0.08 * 0.08, 0.075 * 0.075); var white = Flat(1, 1, 1); var zf = front;
    foreach (var side in new[] { -1, 1 }) {
      var e = new Model3DGroup(); e.Children.Add(new GeometryModel3D(Ball(0.082, 20), ink) { Transform = new ScaleTransform3D(0.82, 1.3, 0.5) }); e.Children.Add(new GeometryModel3D(Ball(0.02, 10), white) { Transform = All(new ScaleTransform3D(1, 1, 0.4), new TranslateTransform3D(0.024, 0.05, 0.036)) });
      e.Transform = All(side < 0 ? lidL : lidR, new TranslateTransform3D(side * 0.15, 0.06, zf + 0.004)); face.Children.Add(e);
    }
    mouth = new(Ball(0.05, 16), ink) { Transform = All(lips, new TranslateTransform3D(0, -0.115, zf - 0.006)) }; face.Transform = look;
    var root = new Model3DGroup(); root.Children.Add(petals); root.Children.Add(face); root.Transform = All(size, new RotateTransform3D(tiltZ), new RotateTransform3D(tiltY), new RotateTransform3D(tiltX), lift);
    var all = new Model3DGroup(); all.Children.Add(light); all.Children.Add(root);
    var view = new Viewport3D { Camera = new PerspectiveCamera(new(0, -0.02, 6.1), V(0, 0, -1), V(0, 1, 0), 24), ClipToBounds = false }; view.Children.Add(new ModelVisual3D { Content = all });
    var soft = new RadialGradientBrush(Color.FromArgb(150, 20, 8, 4), Color.FromArgb(0, 20, 8, 4)); soft.Freeze(); shadow = new() { Fill = soft, IsHitTestVisible = false, VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Center };
    SizeChanged += (_, s) => { shadow.Width = s.NewSize.Width * 0.62; shadow.Height = s.NewSize.Height * 0.13; shadow.Margin = new(0, 0, 0, s.NewSize.Height * 0.015); };
    Children.Add(shadow); Children.Add(view); FlowDirection = FlowDirection.LeftToRight;
    beat = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(33) }; beat.Tick += (_, _) => Beat(); IsVisibleChanged += (_, _) => { if (IsVisible) Wake(); else beat.Stop(); };
  }
  void Wake() { beat.Interval = TimeSpan.FromMilliseconds(mood is Mood.Ready ? 50 : mood == Mood.Asleep ? 90 : 33); if (IsVisible && !beat.IsEnabled) { last = clock.Elapsed.TotalSeconds; beat.Start(); } }

  // ---- the light stays where it is while the shape turns
  double sx = 9, sy, sz, st;
  void Shade(bool force = false) {
    double x = tiltX.Angle, y = tiltY.Angle, z = tiltZ.Angle, t = turn.Angle; if (!force && Math.Abs(x - sx) + Math.Abs(y - sy) + Math.Abs(z - sz) + Math.Abs(t - st) < 0.5) return; (sx, sy, sz, st) = (x, y, z, t);
    var m = Matrix3D.Identity; m.Rotate(new Quaternion(V(0, 0, 1), t + z)); m.Rotate(new Quaternion(V(0, 1, 0), y)); m.Rotate(new Quaternion(V(1, 0, 0), x));
    var uv = new PointCollection(nor.Length / 3); for (var i = 0; i < nor.Length; i += 3) { double a = nor[i], b = nor[i + 1], c = nor[i + 2]; uv.Add(new(0.5 + 0.49 * (a * m.M11 + b * m.M21 + c * m.M31), 0.5 - 0.49 * (a * m.M12 + b * m.M22 + c * m.M32))); }
    uv.Freeze(); mesh.TextureCoordinates = uv;
  }

  double dt; void Ease(ref double a, double b, double k) => a += (b - a) * (1 - Math.Exp(-k * dt));
  void Beat() {
    var t = clock.Elapsed.TotalSeconds; dt = Math.Min(0.12, t - last); last = t; var calm = Calm; var asleep = mood == Mood.Asleep;
    Ease(ref awake, asleep ? 0 : 1, 9); Ease(ref v, Voice, 22); kick *= Math.Exp(-5 * dt);
    var want = calm ? 0 : mood == Mood.Thinking ? 2.6 : mood == Mood.Acting ? 1.15 : 0; Ease(ref spinV, want, 4); spin += spinV * dt; if (want == 0 && spinV < 0.25) { const double q = Math.PI / 6; Ease(ref spin, Math.Round(spin / q) * q, 5); }
    turn.Angle = -spin * 180 / Math.PI % 360;
    double breath = calm ? 0 : Math.Sin(t * (asleep ? 1.3 : 2.2)) * 0.016, pop = Math.Sin(kick * 9) * kick * 0.07, s = 0.93 + awake * 0.06 + v * 0.05 + pop; size.ScaleX = size.ScaleZ = s - breath * 0.6; size.ScaleY = s + breath;
    var bob = calm ? 0 : Math.Sin(t * 1.7) * 0.022 * awake; lift.OffsetY = bob; shadow.Opacity = 0.75 - bob * 4 - (1 - awake) * 0.1;
    Ease(ref gx, asleep ? 0 : mood == Mood.Thinking ? 0.35 : Gaze.X, 7); Ease(ref gy, asleep ? 0 : mood == Mood.Thinking ? 0.7 : Gaze.Y, 7);
    const double deg = 180 / Math.PI; tiltX.Angle = -gy * 0.2 * deg; tiltY.Angle = gx * 0.3 * deg; tiltZ.Angle = calm ? 0 : Math.Sin(t * 0.9) * 0.02 * deg; look.OffsetX = gx * 0.045; look.OffsetY = gy * 0.035;
    if (t > blinkAt) { blink = 1; blinkAt = t + 2.4 + dice.NextDouble() * 3.6; } blink = Math.Max(0, blink - dt * 7);
    Ease(ref open, asleep ? 0.09 : mood == Mood.Trouble ? 0.55 : mood == Mood.Listening ? 1.1 : 1, 14); lidL.ScaleY = lidR.ScaleY = Math.Max(0.07, open * (1 - Math.Sin(blink * Math.PI)));
    var talks = v > 0.03; if (talks != face.Children.Contains(mouth)) { if (talks) face.Children.Add(mouth); else face.Children.Remove(mouth); } lips.ScaleX = 0.75 + v * 0.4; lips.ScaleY = Math.Max(0.01, v * 1.25);
    var l = (byte)(255 * (0.86 + awake * 0.14)); light.Color = Color.FromRgb(l, l, l); Shade();
    if (calm && Math.Abs(awake - (asleep ? 0 : 1)) < 0.01 && Voice == 0 && v < 0.01 && Math.Abs(gx - Gaze.X) < 0.01 && mood is not (Mood.Thinking or Mood.Acting)) beat.Stop();
  }
}
