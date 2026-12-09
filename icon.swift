import Cocoa
// Generates AppIcon.png (1024px): dark squircle, Claude spark, small "island" pill on top.
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S), flipped: false) { _ in
  let ctx = NSGraphicsContext.current!.cgContext
  let body = CGRect(x: 100, y: 100, width: 824, height: 824)
  let sq = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
  ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
  NSColor.black.setFill(); sq.fill(); ctx.restoreGState()
  sq.addClip()
  NSGradient(starting: NSColor(red: 0.20, green: 0.19, blue: 0.18, alpha: 1),
             ending: NSColor(red: 0.07, green: 0.07, blue: 0.065, alpha: 1))!.draw(in: body, angle: -90)
  let orange = NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1)
  // glow
  let c = CGPoint(x: 512, y: 470)
  NSGradient(colors: [orange.withAlphaComponent(0.35), orange.withAlphaComponent(0)])!
    .draw(fromCenter: c, radius: 0, toCenter: c, radius: 330, options: [])
  // spark
  func spark(center: CGPoint, R: CGFloat, width: CGFloat, color: NSColor) {
    let lens: [CGFloat] = [1, 0.72, 0.92, 0.68, 0.98, 0.75, 0.9, 0.7, 1, 0.74, 0.88, 0.7]
    let p = NSBezierPath()
    for (i, l) in lens.enumerated() {
      let a = CGFloat(i) / CGFloat(lens.count) * .pi * 2 + .pi / 2
      p.move(to: CGPoint(x: center.x + cos(a) * R * 0.05, y: center.y + sin(a) * R * 0.05))
      p.line(to: CGPoint(x: center.x + cos(a) * R * l * 0.9, y: center.y + sin(a) * R * l * 0.9))
    }
    p.lineWidth = width; p.lineCapStyle = .round; color.setStroke(); p.stroke()
  }
  spark(center: c, R: 280, width: 34, color: orange)
  // island pill
  let pill = CGRect(x: 512 - 210, y: 924 - 70 - 96, width: 420, height: 96)
  let pp = NSBezierPath(roundedRect: pill, xRadius: 48, yRadius: 48)
  NSColor.black.setFill(); pp.fill()
  NSColor.white.withAlphaComponent(0.10).setStroke(); pp.lineWidth = 3; pp.stroke()
  spark(center: CGPoint(x: pill.minX + 56, y: pill.midY), R: 32, width: 6, color: orange)
  let bar = NSBezierPath(roundedRect: CGRect(x: pill.minX + 104, y: pill.midY - 9, width: 180, height: 18), xRadius: 9, yRadius: 9)
  NSColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 0.75).setFill(); bar.fill()
  let dot = NSBezierPath(ovalIn: CGRect(x: pill.maxX - 62, y: pill.midY - 14, width: 28, height: 28))
  NSColor(red: 0.56, green: 0.72, blue: 0.51, alpha: 1).setFill(); dot.fill()
  return true
}
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
