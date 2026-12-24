// The stage: one full-screen Metal view draws the night, the light and the ball; the character stands inside the ball.
// It reads Pulse on every frame, so nothing here goes through SwiftUI.
import MetalKit
import SceneKit
import SwiftUI

/// What the stage shows right now. Written by the conversation, read on every frame.
final class Pulse {
  static let shared = Pulse()
  var mood: Mood = .asleep, mic: CGFloat = 0, voice: CGFloat = 0, wakes = 0
  var center = CGPoint(x: 200, y: 600), radius: CGFloat = 110  // where the screen wants the ball, in points
  var hidden = false
}

struct Stage: UIViewRepresentable {
  func makeUIView(context: Context) -> StageView { StageView(frame: .zero) }
  func updateUIView(_ v: StageView, context: Context) {}
}

final class StageView: UIView, MTKViewDelegate {
  private struct Uniforms {
    var size = SIMD2<Float>(1, 1), center = SIMD2<Float>(0, 0), radius: Float = 1, time: Float = 0, spin: Float = 0, mic: Float = 0, voice: Float = 0,
      think: Float = 0, trouble: Float = 0, birth: Float = 0, awake: Float = 0, px: Float = 2
  }
  private struct Spring {
    var x: CGFloat, v: CGFloat = 0
    mutating func step(_ to: CGFloat, _ dt: CGFloat, k: CGFloat = 150, soft: CGFloat = 0.66) {
      let n = max(1, Int(ceil(dt / 0.008)))
      let h = dt / CGFloat(n)
      for _ in 0..<n {
        v += ((to - x) * k - v * 2 * sqrt(k) * soft) * h
        x += v * h
      }
    }
  }
  private let metal = MTKView(), body = SCNView(), char = Character3D()
  private var queue: MTLCommandQueue?, pipe: MTLRenderPipelineState?, u = Uniforms()
  private var x = Spring(x: 200), y = Spring(x: 600), r = Spring(x: 4), last = 0.0, began = CACurrentMediaTime(), wakes = 0, spinV: CGFloat = 0,
    placed = false
  private static let side: CGFloat = 300
  private var top = 60, late: CGFloat = 0, settled = 0.0  // frames a second when he is awake; how many came late

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = UIColor(named: "Night")
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    accessibilityElementsHidden = true
    metal.device = MTLCreateSystemDefaultDevice()
    metal.delegate = self
    metal.colorPixelFormat = .bgra8Unorm
    metal.framebufferOnly = true
    metal.isOpaque = true
    metal.preferredFramesPerSecond = 60
    metal.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    metal.contentScaleFactor = 2
    addSubview(metal)
    body.frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
    body.scene = char.scene
    body.pointOfView = char.camera
    body.delegate = char
    body.backgroundColor = .clear
    body.isOpaque = false
    body.antialiasingMode = .multisampling4X
    body.rendersContinuously = true
    body.isPlaying = true
    body.preferredFramesPerSecond = 60
    body.isUserInteractionEnabled = false
    addSubview(body)
    if let d = metal.device {
      queue = d.makeCommandQueue()
      do {  // the shader is built on the phone itself, a few milliseconds
        let lib = try d.makeLibrary(source: Self.shader, options: nil)
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = lib.makeFunction(name: "corner")
        p.fragmentFunction = lib.makeFunction(name: "night")
        p.colorAttachments[0].pixelFormat = metal.colorPixelFormat
        pipe = try d.makeRenderPipelineState(descriptor: p)
      } catch { note("shader: \(error)") }
    }
    let nc = NotificationCenter.default
    nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.rest(true) }
    nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in self?.rest(false) }
    for n in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
      nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.pace() }
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  private func rest(_ on: Bool) {
    metal.isPaused = on
    body.isPlaying = !on
    body.rendersContinuously = !on
    last = 0
    if !on {
      late = 0
      pace()
    }
  }
  /// As smooth as the screen can be, and sixty when the phone is saving its battery or is hot.
  private func pace() {
    let i = ProcessInfo.processInfo
    top =
      i.isLowPowerModeEnabled || i.thermalState == .serious || i.thermalState == .critical ? 60 : max(60, window?.screen.maximumFramesPerSecond ?? 60)
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    pace()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    metal.frame = bounds
    metal.contentScaleFactor = 2
  }
  func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}

  func draw(in v: MTKView) {
    let now = CACurrentMediaTime()
    let dt = CGFloat(last == 0 ? 0.016 : min(0.05, now - last))
    let p = Pulse.shared
    last = now
    let calm = Calm.on
    let scale = v.drawableSize.width / max(1, bounds.width)
    func ease(_ a: inout Float, _ b: CGFloat, _ k: CGFloat) { a += (Float(b) - a) * Float(1 - exp(-k * dt)) }
    if !placed, bounds.width > 0 {
      placed = true
      x.x = p.center.x
      y.x = p.center.y
      r.x = p.radius * 0.2
    }
    if p.wakes != wakes {
      wakes = p.wakes
      if !calm {
        r.x = min(r.x, p.radius * 0.24)
        r.v = p.radius * 9
        spinV = 19
        u.birth = 1
        char.whirl = 15
      } else {
        u.birth = 0.25
      }
    }
    x.step(p.center.x, dt, k: 120, soft: 0.8)
    y.step(p.center.y, dt, k: 120, soft: 0.8)
    r.step(p.hidden ? 0 : p.radius, dt)
    let think = p.mood == .thinking ? 1.0 : p.mood == .acting ? 0.6 : 0
    ease(&u.think, think, 5)
    ease(&u.awake, p.mood == .asleep ? 0 : 1, 7)
    ease(&u.trouble, p.mood == .trouble ? 1 : 0, 6)
    ease(&u.mic, p.mood == .listening ? p.mic : 0, 15)
    ease(&u.voice, p.voice, 18)
    u.birth *= Float(exp(-2.5 * dt))
    spinV *= exp(-2.7 * dt)
    u.spin += Float((spinV + (calm ? 0.12 : 0.28 + 2.5 * CGFloat(u.think) + 0.9 * CGFloat(u.mic) + 0.7 * CGFloat(u.voice))) * dt)
    u.time = Float(now - began).truncatingRemainder(dividingBy: 3600)
    u.size = SIMD2(Float(v.drawableSize.width), Float(v.drawableSize.height))
    u.px = Float(scale)
    let breath = calm ? 0 : sin(CGFloat(now) * 1.6) * 0.012
    let big = max(0.5, r.x) * (1 + CGFloat(u.mic) * 0.055 + CGFloat(u.voice) * 0.03 + breath)
    u.center = SIMD2(Float(x.x * scale), Float(y.x * scale))
    u.radius = Float(big * scale)
    char.mood = p.mood
    char.mic = p.mic
    char.voice = p.voice
    body.center = CGPoint(x: x.x, y: y.x)
    let k = big * 1.52 / Self.side
    body.transform = CGAffineTransform(scaleX: k, y: k)
    body.alpha = min(1, big / 18)
    let fps = p.mood == .asleep && u.birth < 0.02 || late > 24 ? 60 : top
    if metal.preferredFramesPerSecond != fps {
      metal.preferredFramesPerSecond = fps
      body.preferredFramesPerSecond = fps
      settled = now
    }
    if fps > 60, now - settled > 0.5 { late = max(0, late + (dt > 0.0125 ? 1 : -0.1)) }  // a phone that cannot keep up stays at sixty, evenly
    guard let pipe, let pass = v.currentRenderPassDescriptor, let b = queue?.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: pass)
    else { return }
    e.setRenderPipelineState(pipe)
    e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
    if let d = v.currentDrawable { b.present(d) }
    b.commit()
  }

  static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size; float2 center; float radius, time, spin, mic, voice, think, trouble, birth, awake, px; };
    struct V { float4 at [[position]]; };
    vertex V corner(uint i [[vertex_id]]) { float2 q = float2((i << 1) & 2, i & 2); V o; o.at = float4(q * 2 - 1, 0, 1); return o; }

    static float grain(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
    static float3 turn(float3 p, float3 k, float a) { float c = cos(a), s = sin(a); return p * c + cross(k, p) * s + k * dot(k, p) * (1 - c); }

    constant float3 TINT[6] = { float3(1.00, 0.44, 0.27), float3(1.00, 0.74, 0.46), float3(0.98, 0.36, 0.52), float3(1.00, 0.93, 0.84), float3(1.00, 0.56, 0.36), float3(0.78, 0.30, 0.62) };

    // Veils of light wound around the ball: sharp on one edge, melting away on the other.
    static float3 veils(float3 p, constant U &u) {
      float3 sum = 0; float t = u.time, live = max(u.mic, u.voice), amp = 0.17 + 0.30 * live + 0.10 * u.think;
      for (int i = 0; i < 6; i++) {
        float f = float(i), way = (i & 1) ? -1.0 : 1.0;
        float3 q = turn(p, normalize(float3(1.0, 0.25 * way, 0.35)), 0.55 + f * 1.04 + 0.12 * sin(t * 0.31 + f)), k = q;
        float lon = atan2(k.x, k.z) + way * (u.spin * (0.75 + 0.13 * f) + f * 1.7);
        float wave = amp * (0.62 * sin(lon * 2.0 + t * 0.9 + f * 1.3) + 0.38 * sin(lon * 3.0 - t * 1.25 + f * 2.1)) * (1.0 - 0.45 * k.y * k.y);
        float s = (k.y - wave - 0.09 * (f - 2.5)) * way, w = min(fwidth(s), 0.25) + 0.004, wide = max(0.01724, w * 0.9);      // near the rim a line gets thinner than a pixel: there it turns softer and paler instead of breaking into dots
        float veil = smoothstep(-w, w, s) * exp(-max(s, 0.0) * (5.2 + 0.9 * f)), line = exp(-abs(s) / wide) * (0.01724 / wide);
        float along = 0.16 + 0.84 * pow(0.5 + 0.5 * sin(lon + f * 1.9 + t * 0.45), 1.7);
        sum += TINT[i] * (veil * 0.50 + line * 0.62) * along;
      }
      return sum;
    }

    fragment float4 night(V in [[stage_in]], constant U &u [[buffer(0)]]) {
      float2 at = in.at.xy, uv = (at - u.center) / u.radius; uv.y = -uv.y;
      float r = length(uv), h = at.y / u.size.y, t = u.time, live = max(u.mic, u.voice), power = mix(0.42, 1.0, u.awake) * (1.0 + 0.35 * live), ang = atan2(uv.y, uv.x);
      float3 warm = mix(float3(1.0, 0.45, 0.28), float3(0.98, 0.38, 0.52), 0.5 + 0.5 * sin(ang + t * 0.5 + u.spin)), grey = float3(0.62, 0.50, 0.50);
      warm = mix(warm, grey, u.trouble * 0.6);

      // the night, and the light the ball throws on it
      float3 c = mix(float3(0.047, 0.034, 0.037), float3(0.075, 0.044, 0.043), h);
      float2 far = (at - u.center) / (u.px * 260.0); float d = length(far * float2(0.82, 1.0));
      c += float3(0.42, 0.155, 0.115) * exp(-d * 2.1) * power * (0.62 + 0.6 * live) * (1.0 - 0.5 * u.trouble);
      c += float3(0.20, 0.06, 0.12) * exp(-length((far - float2(0.35 * sin(t * 0.37), -0.25)) * float2(0.7, 0.95)) * 1.9) * power * 0.7;

      // outside the ball: a halo that follows the voice, and the swirl of waking up
      float out = max(0.0, r - 1.0);
      c += warm * exp(-out * 5.2) * (0.20 + 0.34 * live + 0.12 * u.think) * power;                       // runs on under the ball, so the edge blends into light and not into the dark
      if (u.think > 0.01) { float a = fract((ang + u.spin * 1.6) / 6.28318); c += TINT[1] * pow(a, 5.0) * (1.0 - smoothstep(0.965, 1.0, a)) * exp(-abs(r - 1.075) * 46.0) * u.think * 0.95; float b = fract((ang + u.spin * 1.6) / 6.28318 + 0.5); c += TINT[2] * pow(b, 5.0) * (1.0 - smoothstep(0.965, 1.0, b)) * exp(-abs(r - 1.075) * 46.0) * u.think * 0.6; }
      if (u.voice > 0.01) { float ring = fract(t * 0.9); c += warm * exp(-pow((r - 1.0 - ring * 0.75) * 9.0, 2.0)) * (1.0 - ring) * u.voice * 0.30; }
      if (u.birth > 0.004) {
        float b = u.birth, arms = pow(0.5 + 0.5 * cos(ang * 3.0 + 6.5 * log(max(r, 0.05)) - u.spin * 2.4), 5.0), open = 1.0 + (1.0 - b) * 2.6;
        c += mix(TINT[1], TINT[2], 0.5 + 0.5 * sin(ang * 2.0 + u.spin)) * arms * smoothstep(0.85, 1.25, r) * exp(-out * (0.7 + 1.9 * (1.0 - b))) * b * 0.95;
        c += TINT[3] * exp(-pow((r - open) * (3.0 + 4.0 * b), 2.0)) * b * b * 0.65;
      }

      // the ball
      float aa = 1.4 / u.radius, inside = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, r);
      if (r < 1.0 + aa + 4.0 / u.radius) {                                           // a few pixels more than the ball: fwidth needs its neighbours in here too
        float rr = min(r, 1.0 - 1.2 / u.radius), z = sqrt(1.0 - rr * rr); float3 n = float3(uv * (rr / max(r, 1e-4)), z);
        float edge = pow(1.0 - z, 2.3);
        float3 b = mix(float3(0.115, 0.042, 0.048), float3(0.40, 0.125, 0.125), edge);
        b += float3(0.34, 0.12, 0.10) * exp(-length(uv - float2(0.0, -0.55)) * 1.9) * 0.8;
        float3 behind = normalize(float3(n.xy * 0.93, -z)); b += veils(behind, u) * 0.40 * power;
        b += veils(n, u) * mix(0.16, 0.95, smoothstep(0.42, 0.97, r)) * power;
        b += warm * edge * (0.34 + 0.4 * live) * power;
        float3 l = normalize(float3(-0.52, 0.72, 0.62)); b += pow(max(dot(n, l), 0.0), 46.0) * 0.42; b += smoothstep(0.80, 0.93, r) * (1.0 - smoothstep(0.95, 0.995, r)) * pow(max(dot(normalize(uv), normalize(float2(-0.45, 0.9))), 0.0), 5.0) * 0.42;
        b = mix(b, float3(dot(b, float3(0.33))) * float3(1.05, 0.96, 0.95), u.trouble * 0.55);
        c = mix(c, b, inside);
      }
      c = 1.0 - exp(-c * 1.32); c += (grain(at + fract(t)) - 0.5) / 190.0;
      return float4(c, 1.0);
    }
    """
}
