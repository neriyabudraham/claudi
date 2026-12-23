// Body: the small 3D character, its floating window, and the live captions.
import AppKit
import SceneKit
import SwiftUI

enum Mood: String { case asleep, listening, thinking, acting, speaking, trouble }

final class Character3D: NSObject, SCNSceneRendererDelegate {
  let scene = SCNScene(), camera = SCNNode()
  private let root = SCNNode(), petals = SCNNode(), face = SCNNode(), eyeL = SCNNode(), eyeR = SCNNode(), mouth = SCNNode(), shadow = SCNNode()
  private let clay = SCNMaterial()
  var mood: Mood = .asleep { didSet { if mood != oldValue { kick = 1 } } }
  var mic: CGFloat = 0, voice: CGFloat = 0, gaze = CGPoint.zero  // gaze: -1...1
  private var kick: CGFloat = 0, last: TimeInterval = 0, spin: CGFloat = 0, spinV: CGFloat = 0, open: CGFloat = 0, m: CGFloat = 0, v: CGFloat = 0,
    gx: CGFloat = 0, gy: CGFloat = 0, blinkAt = 2.0, blink: CGFloat = 0, awake: CGFloat = 0, zf: CGFloat = 0.4
  static let coral = NSColor(srgbRed: 0.80, green: 0.40, blue: 0.275, alpha: 1)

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
      for i in 0..<nv {
        let x = p.load(fromByteOffset: 8 + i * 12, as: Float.self)
        let y = p.load(fromByteOffset: 12 + i * 12, as: Float.self)
        let z = p.load(fromByteOffset: 16 + i * 12, as: Float.self)
        if abs(abs(x) - 0.15) < 0.03, abs(y - 0.05) < 0.03 { zf = max(zf == 0.4 ? 0 : zf, CGFloat(z)) }
      }
    }
    let ink = SCNMaterial()
    ink.lightingModel = .physicallyBased
    ink.diffuse.contents = NSColor(srgbRed: 0.12, green: 0.08, blue: 0.075, alpha: 1)
    ink.roughness.contents = 0.12
    let glint = SCNMaterial()
    glint.lightingModel = .constant
    glint.diffuse.contents = NSColor.white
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
    let sp = SCNPlane(width: 1.7, height: 0.42)
    let sm = SCNMaterial()
    sm.lightingModel = .constant
    sm.diffuse.contents = Self.blob()
    sm.writesToDepthBuffer = false
    sm.blendMode = .alpha
    sp.materials = [sm]
    shadow.geometry = sp
    shadow.position = SCNVector3(0, -1.13, -0.3)
    shadow.opacity = 0.42
    scene.rootNode.addChildNode(shadow)
    camera.camera = SCNCamera()
    camera.camera!.fieldOfView = 24
    camera.camera!.wantsHDR = false
    camera.position = SCNVector3(0, -0.02, 6.1)
    scene.rootNode.addChildNode(camera)
    scene.background.contents = NSColor.clear
    scene.lightingEnvironment.contents = Self.sky()
    scene.lightingEnvironment.intensity = 1.05
    func light(_ t: SCNLight.LightType, _ i: CGFloat, _ c: NSColor, _ p: SCNVector3) {
      let n = SCNNode()
      n.light = SCNLight()
      n.light!.type = t
      n.light!.intensity = i
      n.light!.color = c
      n.position = p
      n.look(at: SCNVector3Zero)
      scene.rootNode.addChildNode(n)
    }
    light(.directional, 760, NSColor(srgbRed: 1, green: 0.95, blue: 0.88, alpha: 1), SCNVector3(-2.4, 3.2, 4))
    light(.directional, 420, NSColor(srgbRed: 1, green: 0.7, blue: 0.6, alpha: 1), SCNVector3(3, -1, -2.5))
  }
  private static func paint(_ s: NSSize, _ f: (CGContext) -> Void) -> NSImage {
    let i = NSImage(size: s)
    i.lockFocus()
    f(NSGraphicsContext.current!.cgContext)
    i.unlockFocus()
    return i
  }
  private static func grad(_ c: [NSColor], _ l: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: c.map(\.cgColor) as CFArray, locations: l)!
  }
  private static func sky() -> NSImage {
    paint(NSSize(width: 512, height: 256)) { c in
      c.drawLinearGradient(
        grad(
          [NSColor(srgbRed: 0.5, green: 0.36, blue: 0.34, alpha: 1), NSColor(srgbRed: 0.78, green: 0.74, blue: 0.74, alpha: 1), .white], [0, 0.5, 1]),
        start: .zero, end: CGPoint(x: 0, y: 256), options: [])
      c.drawRadialGradient(
        grad([.white, NSColor.white.withAlphaComponent(0)], [0, 1]), startCenter: CGPoint(x: 170, y: 190), startRadius: 0,
        endCenter: CGPoint(x: 170, y: 190), endRadius: 80, options: [])
    }
  }
  private static func blob() -> NSImage {
    paint(NSSize(width: 256, height: 256)) { c in
      c.drawRadialGradient(
        grad([NSColor.black, NSColor.black.withAlphaComponent(0.35), NSColor.black.withAlphaComponent(0)], [0, 0.45, 1]),
        startCenter: CGPoint(x: 128, y: 128), startRadius: 0, endCenter: CGPoint(x: 128, y: 128), endRadius: 128, options: [])
    }
  }

  func renderer(_ r: SCNSceneRenderer, updateAtTime t: TimeInterval) {
    let dt = last == 0 ? 0.016 : min(0.05, t - last)
    last = t
    step(t, CGFloat(dt))
  }
  func step(_ t: TimeInterval, _ dt: CGFloat) {
    func ease(_ a: inout CGFloat, _ b: CGFloat, _ k: CGFloat) { a += (b - a) * (1 - exp(-k * dt)) }
    let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ease(&awake, mood == .asleep ? 0 : 1, 9)
    ease(&m, mood == .listening ? mic : 0, 16)
    ease(&v, voice, 22)
    kick *= exp(-5 * dt)
    let want: CGFloat = calm ? 0 : mood == .thinking ? 2.6 : mood == .acting ? 1.15 : 0
    ease(&spinV, want, 4)
    spin += spinV * dt
    if want == 0 {
      let q = CGFloat.pi / 6
      let rest = (spin / q).rounded() * q
      if spinV < 0.25 { ease(&spin, rest, 5) }
    }
    petals.eulerAngles.z = -spin
    let breath = CGFloat(sin(t * (mood == .asleep ? 1.3 : 2.2))) * (calm ? 0 : 0.016)
    let pulse = m * 0.13 + v * 0.05
    let pop = CGFloat(sin(Double(kick) * 9)) * kick * 0.07
    let s = 0.93 + awake * 0.06 + pulse + pop
    root.scale = SCNVector3(s - breath * 0.6, s + breath, s)
    let bob = calm ? 0 : CGFloat(sin(t * 1.7)) * 0.022 * awake
    root.position.y = bob
    shadow.opacity = 0.40 - bob * 2 - (1 - awake) * 0.06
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
    eyeL.scale.y = max(0.07, open * lid)
    eyeR.scale.y = eyeL.scale.y
    mouth.scale = SCNVector3(0.75 + v * 0.4, max(0.01, v * 1.25), 0.3)
    mouth.opacity = v > 0.03 ? 1 : 0
    clay.diffuse.intensity = 0.86 + awake * 0.14
  }
  static func icon() -> NSImage {
    let face = snapshot(.listening, 1024)
    return paint(NSSize(width: 512, height: 512)) { c in
      c.addPath(CGPath(roundedRect: CGRect(x: 50, y: 50, width: 412, height: 412), cornerWidth: 94, cornerHeight: 94, transform: nil))
      c.clip()
      c.drawLinearGradient(
        grad([NSColor(srgbRed: 0.93, green: 0.89, blue: 0.84, alpha: 1), NSColor(srgbRed: 1, green: 0.985, blue: 0.965, alpha: 1)], [0, 1]),
        start: CGPoint(x: 0, y: 50), end: CGPoint(x: 0, y: 462), options: [])
      face.draw(in: NSRect(x: 66, y: 60, width: 380, height: 380))
    }
  }
  static func snapshot(_ mood: Mood, _ px: Int, voice: CGFloat = 0, gaze: CGPoint = .zero) -> NSImage {  // for the icon and for checks without a screen
    let c = Character3D()
    c.mood = mood
    c.voice = voice
    c.gaze = gaze
    c.blinkAt = 1e9
    for i in 0..<150 { c.step(Double(i) / 60, 1.0 / 60) }
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = c.scene
    r.pointOfView = c.camera
    return r.snapshot(atTime: 0, with: CGSize(width: px, height: px), antialiasingMode: .multisampling4X)
  }
}

final class CharacterView: SCNView {
  var onTap: (() -> Void)?, menuMaker: (() -> NSMenu)?, onMoved: (() -> Void)?
  private var grab = CGPoint.zero, moved = false
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {
    grab = e.locationInWindow
    moved = false
  }
  override func mouseDragged(with e: NSEvent) {
    guard let w = window else { return }
    let p = NSEvent.mouseLocation
    let o = CGPoint(x: p.x - grab.x, y: p.y - grab.y)
    if !moved, hypot(o.x - w.frame.minX, o.y - w.frame.minY) < 4 { return }
    moved = true
    w.setFrameOrigin(o)
    onMoved?()
  }
  override func mouseUp(with e: NSEvent) {
    if !moved { onTap?() } else if let w = window { UserDefaults.standard.set(NSStringFromPoint(w.frame.origin), forKey: "place") }
  }
  override func rightMouseDown(with e: NSEvent) { if let m = menuMaker?() { NSMenu.popUpContextMenu(m, with: e, for: self) } }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .button }
  override func accessibilityPerformPress() -> Bool {
    onTap?()
    return true
  }
}

final class CaptionModel: ObservableObject {
  @Published var text = ""
  @Published var note = false
  @Published var below = false
}  // below = the bubble hangs under the character: no room above
struct Pill: View {
  static let room = CGSize(width: 384, height: 420), font = NSFont.systemFont(ofSize: 16, weight: .medium)  // Claudi's bubble holds a whole answer
  static func height(_ t: String) -> CGFloat {
    min(
      room.height,
      ceil(
        (t as NSString).boundingRect(
          with: CGSize(width: room.width - 52, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
        ).height * 1.06) + 38)
  }
  @ObservedObject var m: CaptionModel
  let mine: Bool  // mine = the user's words
  var body: some View {
    VStack {
      if !m.text.isEmpty {
        Text(m.text).font(.system(size: mine ? 15 : 16, weight: .medium)).lineLimit(mine ? 3 : 19).truncationMode(mine ? .head : .tail)
          .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
          .foregroundStyle(mine ? Color.white : Color(red: 0.16, green: 0.1, blue: 0.09))
          .padding(.horizontal, 14).padding(.vertical, 9)
          .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous).fill(
              mine ? Color(red: 0.11, green: 0.1, blue: 0.11).opacity(0.93) : Color(red: 1, green: 0.965, blue: 0.94))
          )
          .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(
              mine ? .white.opacity(0.14) : Color(nsColor: Character3D.coral).opacity(0.35))
          )
          .shadow(color: .black.opacity(0.22), radius: 9, y: 3).transition(.opacity.combined(with: .scale(scale: 0.94))).padding(mine ? 0 : 10)
      }
    }.frame(width: mine ? 340 : Self.room.width, height: mine ? 170 : Self.room.height, alignment: mine || m.below ? .top : .bottom).environment(
      \.layoutDirection, .rightToLeft
    ).animation(.easeOut(duration: 0.13), value: m.text.isEmpty)
  }
}

final class Stage {  // the character window + both caption windows
  let me = CaptionModel(), him = CaptionModel(), char = Character3D()
  private(set) var panel: NSPanel!, view: CharacterView!
  private var mine: NSPanel!, his: NSPanel!, tall = ("", CGFloat(0)), touch: Touch!, chips: ChipPanel!
  static func floating(_ r: NSRect) -> NSPanel {
    let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .screenSaver
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    p.animationBehavior = .none
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    return p
  }
  init() {
    let s = Config.shared.size
    let f = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    var o = CGPoint(x: f.maxX - s - 28, y: f.minY + 28)
    if let t = UserDefaults.standard.string(forKey: "place") {
      let p = NSPointFromString(t)
      if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -s / 3, dy: -s / 3).contains(CGPoint(x: p.x + s / 2, y: p.y + s / 2)) }) { o = p }
    }
    panel = Self.floating(NSRect(origin: o, size: NSSize(width: s, height: s)))
    view = CharacterView(frame: NSRect(x: 0, y: 0, width: s, height: s), options: nil)
    view.scene = char.scene
    view.pointOfView = char.camera
    view.delegate = char
    view.backgroundColor = .clear
    view.antialiasingMode = .multisampling4X
    view.rendersContinuously = true
    view.preferredFramesPerSecond = 20
    view.setAccessibilityLabel("קלודי")
    view.setAccessibilityHelp("לחיצה מתחילה שיחה או עוצרת. גרירה מזיזה.")
    panel.contentView = view
    panel.orderFrontRegardless()
    mine = Self.floating(NSRect(x: 0, y: 0, width: 340, height: 170))
    mine.ignoresMouseEvents = true
    mine.contentView = NSHostingView(rootView: Pill(m: me, mine: true))
    his = Self.floating(NSRect(origin: .zero, size: Pill.room))
    his.ignoresMouseEvents = true
    his.contentView = NSHostingView(rootView: Pill(m: him, mine: false))
    touch = Touch()
    chips = ChipPanel()
  }
  func ping(_ p: CGPoint) { touch.at(p) }
  func resize() {
    let s = Config.shared.size
    panel.setFrame(NSRect(origin: panel.frame.origin, size: NSSize(width: s, height: s)), display: true)
    view.frame = NSRect(x: 0, y: 0, width: s, height: s)
  }
  func mood(_ m: Mood) {
    char.mood = m
    view.preferredFramesPerSecond = m == .asleep ? 20 : 60
  }
  func follow() {  // called often: captions stay with the cursor, gaze follows it, clicks beside the body pass through
    let p = NSEvent.mouseLocation
    let f = panel.frame
    let c = CGPoint(x: f.midX, y: f.midY)
    let d = hypot(p.x - c.x, p.y - c.y)
    let e = touch.eye ?? p
    char.gaze = CGPoint(x: max(-1, min(1, (e.x - c.x) / 500)), y: max(-1, min(1, (e.y - c.y) / 400)))
    chips.follow(f)
    let through = d > f.width * 0.46 || Hands.shared.busy
    if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }
    place(mine, !me.text.isEmpty) { s in
      var o = CGPoint(x: p.x - 170, y: p.y - 170 - 22)
      if o.y < s.minY - 90 { o.y = p.y - 60 }
      o.x = max(s.minX + 4, min(s.maxX - 344, o.x))
      return o
    }
    if him.text.isEmpty { if him.below { him.below = false } } else if tall.0 != him.text { tall = (him.text, Pill.height(him.text)) }
    place(his, !him.text.isEmpty) { s in
      let over = s.maxY - f.maxY
      let under = f.minY - s.minY
      let w = Pill.room
      if !him.below, over < tall.1, under > over { him.below = true }
      return CGPoint(x: max(s.minX, min(s.maxX - w.width, f.midX - w.width / 2)), y: him.below ? f.minY + 5 - w.height : f.maxY - 5)
    }
  }
  private func place(_ w: NSPanel, _ show: Bool, _ at: (NSRect) -> CGPoint) {
    if !show {
      if w.isVisible { w.orderOut(nil) }
      return
    }
    let p = w === mine ? NSEvent.mouseLocation : CGPoint(x: panel.frame.midX, y: panel.frame.midY)
    let s = (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main!).visibleFrame
    w.setFrameOrigin(at(s))
    if !w.isVisible { w.orderFrontRegardless() }
  }
}
