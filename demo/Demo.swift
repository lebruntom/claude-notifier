// Demo renderer: plays a scripted, fake scenario with the real island views
// and writes demo.mp4 + demo.gif. Built by make-demo.sh (not part of the app).
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let W: CGFloat = 1280, H: CGFloat = 720, SCALE: CGFloat = 1.5, FPS = 30

func mk(_ d: [String: Any]) -> Session {
  try! JSONDecoder().decode(Session.self, from: JSONSerialization.data(withJSONObject: d))
}
var nowTS: Double { Date().timeIntervalSince1970 }

struct DemoFrame {
  var sessions: [Session] = []; var alerts: [Session] = []
  var hovering = false; var draft = ""
  var cursor = CGPoint(x: 980, y: 560); var click: CGFloat = 0
  var bounce: CGFloat = 1; var caption = ""; var subcaption = ""; var showIsland = true
}

let codeHues: [Color] = [Color(red: 0.55, green: 0.7, blue: 0.95), Color(red: 0.8, green: 0.6, blue: 0.9),
                         Color(red: 0.6, green: 0.8, blue: 0.6), Color(white: 0.5)]
struct FakeWindow: View {
  let seed: Int
  func codeLine(_ i: Int) -> some View {
    let w: CGFloat = CGFloat((i * 37 + seed * 53) % 260 + 60)
    let indent: CGFloat = CGFloat((i + seed) % 4 * 18)
    let hue: Color = codeHues[(i * 3 + seed) % 4]
    return Capsule().fill(hue.opacity(0.45)).frame(width: w, height: 7).padding(.leading, indent)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) { ForEach(0..<3) { _ in Circle().fill(Color.white.opacity(0.18)).frame(width: 10, height: 10) }; Spacer() }
        .padding(.horizontal, 12).frame(height: 28).background(Color(white: 0.16))
      HStack(alignment: .top, spacing: 0) {
        Rectangle().fill(Color(white: 0.13)).frame(width: 150)
        VStack(alignment: .leading, spacing: 9) {
          ForEach(0..<16, id: \.self) { i in codeLine(i) }
          Spacer()
        }.padding(18)
        Spacer(minLength: 0)
      }.background(Color(white: 0.11))
    }
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
  }
}

struct DemoScene: View {
  @ObservedObject var s: Store; let f: DemoFrame
  var glowColor: Color { s.alerts.first.map { $0.state == "waiting" ? amber : sage } ?? claudeOrange }
  var body: some View {
    ZStack(alignment: .topLeading) {
      LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.24), Color(red: 0.24, green: 0.15, blue: 0.27),
                              Color(red: 0.42, green: 0.22, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
      FakeWindow(seed: 1).frame(width: 640, height: 430).offset(x: 70, y: 120)
      FakeWindow(seed: 4).frame(width: 600, height: 400).offset(x: 600, y: 230)
      // menu bar
      HStack(spacing: 14) {
        Spacer()
        Image(nsImage: sparkImage(color: nsOrange, size: 15))
        Text("Wed 10:42").font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.9))
      }.padding(.horizontal, 16).frame(width: W, height: 28).background(Color.black.opacity(0.35))
      if f.showIsland {
        VStack(spacing: 0) {
          IslandView(s: s)
            .background(pillShape(s.mini).fill(glowColor).blur(radius: 14).opacity(0.35))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
            .scaleEffect(f.bounce, anchor: .top)
            .padding(.top, s.miniTop)
          Spacer()
        }.frame(width: W, height: H)
      }
      // caption
      VStack(spacing: 8) {
        Spacer()
        if !f.caption.isEmpty {
          Text(f.caption).font(.system(size: 34, weight: .bold, design: .rounded)).foregroundColor(.white)
            .shadow(color: .black.opacity(0.6), radius: 10, y: 3)
        }
        if !f.subcaption.isEmpty {
          Text(f.subcaption).font(.system(size: 18, weight: .medium, design: .rounded)).foregroundColor(.white.opacity(0.85))
            .shadow(color: .black.opacity(0.6), radius: 8, y: 2)
        }
      }.padding(.bottom, 54).frame(width: W, height: H)
      // cursor
      ZStack {
        if f.click > 0 {
          Circle().stroke(Color.white.opacity(Double(1 - f.click)), lineWidth: 3)
            .frame(width: 14 + 30 * f.click, height: 14 + 30 * f.click)
        }
        Image(systemName: "cursorarrow").font(.system(size: 26)).foregroundColor(.white)
          .shadow(color: .black.opacity(0.8), radius: 2).offset(x: 8, y: 12)
      }.position(f.cursor)
    }
    .frame(width: W, height: H).clipped()
  }
}

// MARK: scenario
func ease(_ t: CGFloat) -> CGFloat { t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 }
func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
  let e = ease(min(max(t, 0), 1)); return CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)
}
func bounce(_ t: CGFloat) -> CGFloat { t > 0.6 ? 1 : 1 + 0.07 * sin(t / 0.6 * .pi * 2.5) * (1 - t / 0.6) }

func webWorking(_ act: String = "Editing CheckoutForm.tsx", done: Int = 2, task: String = "Add a validated checkout form with Stripe") -> Session {
  mk(["id": "web", "state": "working", "cwd": "/demo/web-app", "ts": nowTS, "started": nowTS - 154, "tools": 14,
      "task": task, "activity": act, "todoDone": done, "todoTotal": 5,
      "thought": "The form needs client-side validation before calling the payment API. I'll add a zod schema and wire errors to each field."])
}
func apiWorking() -> Session {
  mk(["id": "api", "state": "working", "cwd": "/demo/api", "ts": nowTS - 1, "started": nowTS - 61, "tools": 6,
      "task": "Add an orders endpoint with pagination", "activity": "Running the test suite",
      "thought": "All 42 tests pass. Next I'll add cursor-based pagination to the orders list."])
}
func apiPermission() -> Session {
  mk(["id": "api", "state": "waiting", "cwd": "/demo/api", "ts": nowTS, "since": nowTS - 3, "requestId": "r1",
      "message": "Permission: Run migrations", "detail": "npm run db:migrate -- --name add_orders_cursor_index",
      "task": "Add an orders endpoint with pagination"])
}
func webDone() -> Session {
  mk(["id": "web", "state": "done", "cwd": "/demo/web-app", "ts": nowTS, "since": nowTS - 4, "replyId": "x1",
      "replyUntil": nowTS + 158, "changes": "3 files, +84, −12",
      "task": "Add a validated checkout form with Stripe",
      "thought": "Done! The checkout form now validates every field with zod and shows inline errors. The Stripe call only fires once the form is valid."])
}

nonisolated(unsafe) let store = Store()
let _quick = { store.quickReplies = ["Continue", "Run the tests", "Commit"]; store.menuBarH = 28 }()
nonisolated(unsafe) var frames: [CGImage] = []
nonisolated(unsafe) var prev: CGImage?

@MainActor func render(_ f: DemoFrame) -> CGImage {
  store.sessions = f.sessions; store.alerts = f.alerts; store.hovering = f.hovering; store.peek = !f.alerts.isEmpty
  store.drafts = f.draft.isEmpty ? [:] : ["web": f.draft]
  let r = ImageRenderer(content: DemoScene(s: store, f: f)); r.scale = SCALE
  return r.cgImage!
}
func blend(_ a: CGImage, _ b: CGImage, _ t: CGFloat) -> CGImage {
  let ctx = CGContext(data: nil, width: b.width, height: b.height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
  let r = CGRect(x: 0, y: 0, width: b.width, height: b.height)
  ctx.draw(a, in: r); ctx.setAlpha(t); ctx.draw(b, in: r); return ctx.makeImage()!
}
@MainActor func segment(_ seconds: Double, fade: Bool = true, _ build: (CGFloat) -> DemoFrame) {
  let n = Int(seconds * Double(FPS)), fadeN = fade ? 8 : 0
  for i in 0..<n {
    var img = render(build(CGFloat(i) / CGFloat(n - 1)))
    if let p = prev, i < fadeN { img = blend(p, img, CGFloat(i + 1) / CGFloat(fadeN + 1)) }
    frames.append(img)
  }
  prev = frames.last
}

@MainActor func runDemo() {
// Pill geometry (scene coords): pill is centered at x = 640, starts at y = 0.
segment(3.2, fade: false) { t in
  var f = DemoFrame(); f.sessions = [webWorking(), apiWorking()]
  f.caption = "Running several Claude Code sessions?"; f.subcaption = "Keep an eye on all of them from the top of your screen"
  f.cursor = lerp(CGPoint(x: 1000, y: 600), CGPoint(x: 900, y: 520), t); return f
}
segment(3.2) { t in
  var f = DemoFrame(); f.sessions = [webWorking("Writing checkout.schema.ts", done: 3), apiWorking()]
  f.hovering = t > 0.3
  f.caption = "See what each one is doing"; f.subcaption = "Current step, progress and Claude's reasoning, live"
  f.cursor = lerp(CGPoint(x: 900, y: 520), CGPoint(x: 700, y: 120), t / 0.35); return f
}
segment(3.8) { t in
  var f = DemoFrame()
  let allowed = t > 0.78
  let api = allowed ? apiWorking() : apiPermission()
  f.sessions = [api, webWorking("Writing checkout.schema.ts", done: 3)]
  f.alerts = allowed ? [] : [api]
  f.bounce = bounce(t * 3)
  f.caption = "Approve permissions in one click"; f.subcaption = "No need to switch back to VS Code"
  f.cursor = lerp(CGPoint(x: 700, y: 140), CGPoint(x: DemoTargets.allow.x, y: DemoTargets.allow.y), (t - 0.2) / 0.45)
  if t > 0.72 { f.click = min(1, (t - 0.72) / 0.15) }
  return f
}
let reply = "Great, now add tests for the form"
segment(5.5) { t in
  var f = DemoFrame()
  let sent = t > 0.9
  let web = sent ? webWorking("Thinking…", done: 0, task: "Add a validated checkout form with Stripe") : webDone()
  f.sessions = [web, apiWorking()]; f.alerts = sent ? [] : [web]
  f.bounce = bounce(t * 4)
  let typed = Int(max(0, min(1, (t - 0.38) / 0.42)) * CGFloat(reply.count))
  f.draft = sent ? "" : String(reply.prefix(typed))
  f.caption = "Reply to Claude right from the pill"; f.subcaption = "It picks up the same session and keeps going"
  f.cursor = lerp(CGPoint(x: DemoTargets.allow.x, y: DemoTargets.allow.y), CGPoint(x: DemoTargets.field.x, y: DemoTargets.field.y), (t - 0.12) / 0.2)
  if t > 0.3 && t < 0.4 { f.click = (t - 0.3) / 0.1 }
  return f
}
segment(3.5) { t in
  var f = DemoFrame()
  f.sessions = [webWorking("Writing CheckoutForm.test.tsx", done: 1, task: "Add a validated checkout form with Stripe"), apiWorking()]
  f.caption = "Claude Notifier"; f.subcaption = "Free & open source for macOS · github.com/lebruntom/claude-notifier"
  f.cursor = lerp(CGPoint(x: DemoTargets.field.x, y: DemoTargets.field.y), CGPoint(x: 1050, y: 560), t); return f
}

// MARK: output
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
if CommandLine.arguments.contains("--stills") {
  for (i, k) in [60, 150, 275, 420, 540].enumerated() where k < frames.count {
    let d = CGImageDestinationCreateWithURL(out.appendingPathComponent("still\(i).png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, frames[k], nil); CGImageDestinationFinalize(d)
  }
  print("stills: \(frames.count) frames"); return
}

// MP4
let mp4 = out.appendingPathComponent("demo.mp4"); try? FileManager.default.removeItem(at: mp4)
let pw = frames[0].width, ph = frames[0].height
let writer = try! AVAssetWriter(outputURL: mp4, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
  AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: pw, AVVideoHeightKey: ph,
  AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000]])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
  kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: pw, kCVPixelBufferHeightKey as String: ph])
writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
for (i, img) in frames.enumerated() {
  while !input.isReadyForMoreMediaData { usleep(2000) }
  var pb: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
  CVPixelBufferLockBaseAddress(pb!, [])
  let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: pw, height: ph, bitsPerComponent: 8,
                      bytesPerRow: CVPixelBufferGetBytesPerRow(pb!), space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
  ctx.draw(img, in: CGRect(x: 0, y: 0, width: pw, height: ph))
  CVPixelBufferUnlockBaseAddress(pb!, [])
  adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(FPS)))
}
input.markAsFinished()
let sem = DispatchSemaphore(value: 0); writer.finishWriting { sem.signal() }; sem.wait()

// GIF (10 fps, 800 px wide)
let gifURL = out.appendingPathComponent("demo.gif")
let gw = 800, gh = Int(Double(gw) * Double(ph) / Double(pw))
let picked = stride(from: 0, to: frames.count, by: 3).map { frames[$0] }
let gd = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, picked.count, nil)!
CGImageDestinationSetProperties(gd, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for img in picked {
  let c = CGContext(data: nil, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  c.interpolationQuality = .high; c.draw(img, in: CGRect(x: 0, y: 0, width: gw, height: gh))
  CGImageDestinationAddImage(gd, c.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
}
CGImageDestinationFinalize(gd)
print("ok: \(frames.count) frames → demo.mp4, demo.gif")

}
MainActor.assumeIsolated { runDemo() }
