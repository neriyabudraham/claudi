// The same small character as on the Mac, for the phone: clay body, blinking eyes, a mouth that moves with the voice.
import SceneKit
import UIKit

enum Mood: String { case asleep, listening, thinking, acting, speaking, trouble }

final class Character3D: NSObject, SCNSceneRendererDelegate {
  let scene = SCNScene(), camera = SCNNode()
  private let root = SCNNode(), petals = SCNNode(), face = SCNNode(), eyeL = SCNNode(), eyeR = SCNNode(), mouth = SCNNode()
  private let clay = SCNMaterial()
  var mood: Mood = .asleep { didSet { if mood != oldValue { kick = 1 } } }
  var mic: CGFloat = 0, voice: CGFloat = 0, gaze = CGPoint.zero  // gaze: -1...1
  var whirl: CGFloat = 0  // the spin of waking up, radians a second
  private var kick: CGFloat = 0, last: TimeInterval = 0, spin: CGFloat = 0, spinV: CGFloat = 0, open: CGFloat = 0, m: CGFloat = 0, v: CGFloat = 0
  private var gx: CGFloat = 0, gy: CGFloat = 0, blinkAt = 2.0, blink: CGFloat = 0, awake: CGFloat = 0, zf: CGFloat = 0.4
  static let coral = UIColor(red: 0.80, green: 0.40, blue: 0.275, alpha: 1)

  override init() {
    super.init()
    let d = try! Data(contentsOf: Bundle.main.url(forResource: "body", withExtension: "bin")!)
    let nv = Int(d.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self) })
    let nf = Int(d.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) })
    func src(_ off: Int, _ s: SCNGeometrySource.Semantic) -> SCNGeometrySource {
      SCNGeometrySource(
        data: d.subdata(in: off..<off + nv * 12), semantic: s, vectorCount: nv, usesFloatComponents: true, componentsPerVector: 3,
        bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
    }
    let g = SCNGeometry(
      sources: [src(8, .vertex), src(8 + nv * 12, .normal)],
      elements: [
        SCNGeometryElement(
          data: d.subdata(in: (8 + nv * 24)..<(8 + nv * 24 + nf * 12)), primitiveType: .triangles, primitiveCount: nf, bytesPerIndex: 4)
      ])
    clay.lightingModel = .physicallyBased
    clay.diffuse.contents = Self.coral
    clay.roughness.contents = 0.62
    clay.metalness.contents = 0.0
    clay.clearCoat.contents = 0.22
    clay.clearCoatRoughness.contents = 0.3
    g.materials = [clay]
    petals.geometry = g
    root.addChildNode(petals)
    root.addChildNode(face)
    scene.rootNode.addChildNode(root)
    d.withUnsafeBytes { p in
      for i in 0..<nv {  // where the front of the body is, so that the face sits on it
        let x = p.load(fromByteOffset: 8 + i * 12, as: Float.self)
        let y = p.load(fromByteOffset: 12 + i * 12, as: Float.self)
        let z = p.load(fromByteOffset: 16 + i * 12, as: Float.self)
        if abs(abs(x) - 0.15) < 0.03, abs(y - 0.05) < 0.03 { zf = max(zf == 0.4 ? 0 : zf, CGFloat(z)) }
      }
    }
    let ink = SCNMaterial()
    ink.lightingModel = .physicallyBased
    ink.diffuse.contents = UIColor(red: 0.12, green: 0.08, blue: 0.075, alpha: 1)
    ink.roughness.contents = 0.12
    let glint = SCNMaterial()
    glint.lightingModel = .constant
    glint.diffuse.contents = UIColor.white
    for (e, s) in [(eyeL, -1.0), (eyeR, 1.0)] {
      let b = SCNSphere(radius: 0.082)
      b.segmentCount = 40
      b.materials = [ink]
      let n = SCNNode(geometry: b)
      n.scale = SCNVector3(0.82, 1.3, 0.5)
      e.addChildNode(n)
      let h = SCNSphere(radius: 0.02)
      h.materials = [glint]
      let hn = SCNNode(geometry: h)
      hn.position = SCNVector3(0.024, 0.05, 0.036)
      hn.scale = SCNVector3(1, 1, 0.4)
      e.addChildNode(hn)
      e.position = SCNVector3(s * 0.15, 0.06, Double(zf) + 0.004)
      face.addChildNode(e)
    }
    let mg = SCNSphere(radius: 0.05)
    mg.segmentCount = 32
    mg.materials = [ink]
    mouth.geometry = mg
    mouth.position = SCNVector3(0, -0.115, Double(zf) - 0.006)
    mouth.scale = SCNVector3(1, 0.01, 0.3)
    face.addChildNode(mouth)
    camera.camera = SCNCamera()
    camera.camera!.fieldOfView = 24
    camera.camera!.wantsHDR = false
    camera.position = SCNVector3(0, -0.02, 6.1)
    scene.rootNode.addChildNode(camera)
    scene.background.contents = UIColor.clear
    scene.lightingEnvironment.contents = Self.sky()
    scene.lightingEnvironment.intensity = 1.05
    func light(_ i: CGFloat, _ c: UIColor, _ p: SCNVector3) {
      let n = SCNNode()
      n.light = SCNLight()
      n.light!.type = .directional
      n.light!.intensity = i
      n.light!.color = c
      n.position = p
      n.look(at: SCNVector3Zero)
      scene.rootNode.addChildNode(n)
    }
    light(760, UIColor(red: 1, green: 0.95, blue: 0.88, alpha: 1), SCNVector3(-2.4, 3.2, 4))
    light(420, UIColor(red: 1, green: 0.7, blue: 0.6, alpha: 1), SCNVector3(3, -1, -2.5))
  }

  private static func sky() -> UIImage {  // what the clay reflects: light from above, warm from below
    let size = CGSize(width: 512, height: 256)
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1
    return UIGraphicsImageRenderer(size: size, format: f).image { r in
      func grad(_ c: [UIColor], _ l: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: c.map(\.cgColor) as CFArray, locations: l)!
      }
      let c = r.cgContext
      c.drawLinearGradient(
        grad([.white, UIColor(red: 0.78, green: 0.74, blue: 0.74, alpha: 1), UIColor(red: 0.5, green: 0.36, blue: 0.34, alpha: 1)], [0, 0.5, 1]),
        start: .zero, end: CGPoint(x: 0, y: 256), options: [])
      let p = CGPoint(x: 170, y: 66)
      c.drawRadialGradient(
        grad([.white, UIColor.white.withAlphaComponent(0)], [0, 1]), startCenter: p, startRadius: 0, endCenter: p, endRadius: 80, options: [])
    }
  }

  func renderer(_ r: SCNSceneRenderer, updateAtTime t: TimeInterval) {
    let dt = last == 0 ? 0.016 : min(0.05, t - last)
    last = t
    step(t, CGFloat(dt))
  }
  func step(_ t: TimeInterval, _ dt: CGFloat) {
    func ease(_ a: inout CGFloat, _ b: CGFloat, _ k: CGFloat) { a += (b - a) * (1 - exp(-k * dt)) }
    let calm = Calm.on
    ease(&awake, mood == .asleep ? 0 : 1, 9)
    ease(&m, mood == .listening ? mic : 0, 16)
    ease(&v, voice, 22)
    kick *= exp(-5 * dt)
    whirl *= exp(-3.4 * dt)
    let want: CGFloat = calm ? 0 : mood == .thinking ? 2.6 : mood == .acting ? 1.15 : 0
    ease(&spinV, want, 4)
    spin += (spinV + (calm ? 0 : whirl)) * dt
    if want == 0, whirl < 1 {
      let q = CGFloat.pi / 6
      let rest = (spin / q).rounded() * q
      if spinV < 0.25 { ease(&spin, rest, 5) }
    }
    petals.eulerAngles.z = Float(-spin)
    let breath = CGFloat(sin(t * (mood == .asleep ? 1.3 : 2.2))) * (calm ? 0 : 0.016)
    let pulse = m * 0.13 + v * 0.05
    let pop = CGFloat(sin(Double(kick) * 9)) * kick * 0.07
    let s = 0.93 + awake * 0.06 + pulse + pop
    root.scale = SCNVector3(s - breath * 0.6, s + breath, s)
    root.position.y = calm ? 0 : Float(CGFloat(sin(t * 1.7)) * 0.022 * awake)
    ease(&gx, mood == .asleep ? 0 : mood == .thinking ? 0.35 : gaze.x, 7)
    ease(&gy, mood == .asleep ? 0 : mood == .thinking ? 0.7 : gaze.y, 7)
    root.eulerAngles = SCNVector3(-gy * 0.2, gx * 0.3, calm ? 0 : CGFloat(sin(t * 0.9)) * 0.02)
    face.position = SCNVector3(gx * 0.045, gy * 0.035, 0)
    if t > blinkAt {
      blink = 1
      blinkAt = t + .random(in: 2.4...6)
    }
    blink = max(0, blink - dt * 7)
    let lid = 1 - CGFloat(sin(Double(blink) * .pi))
    ease(&open, mood == .asleep ? 0.09 : mood == .trouble ? 0.55 : mood == .listening ? 1.1 : 1, 14)
    eyeL.scale.y = Float(max(0.07, open * lid))
    eyeR.scale.y = eyeL.scale.y
    mouth.scale = SCNVector3(0.75 + v * 0.4, max(0.01, v * 1.25), 0.3)
    mouth.opacity = v > 0.03 ? 1 : 0
    clay.diffuse.intensity = 0.86 + awake * 0.14
  }
}

enum Calm {
  static var on = UIAccessibility.isReduceMotionEnabled
  static func watch() {
    NotificationCenter.default.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main) { _ in
      on = UIAccessibility.isReduceMotionEnabled
    }
  }
}
