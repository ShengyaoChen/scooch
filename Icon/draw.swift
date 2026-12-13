// Draws the app icon. Usage: swift Icon/draw.swift <output folder>
import AppKit

func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
func round(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
func fill(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) { NSGradient(starting: bottom, ending: top)!.draw(in: path, angle: 90) }
func shadowed(_ blur: CGFloat, _ dy: CGFloat, _ alpha: CGFloat, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow(); s.shadowBlurRadius = blur; s.shadowOffset = NSSize(width: 0, height: dy); s.shadowColor = color(0, alpha); s.set()
    body()
    NSGraphicsContext.restoreGraphicsState()
}
/// A window: rounded card with three dots.
func window(_ r: CGRect, _ top: Int, _ bottom: Int, dots: Int, radius: CGFloat = 56) {
    shadowed(40, -14, 0.35) { color(bottom).setFill(); round(r, radius).fill() }
    fill(round(r, radius), color(top), color(bottom))
    color(dots).setFill()
    for i in 0..<3 { NSBezierPath(ovalIn: CGRect(x: r.minX + 46 + CGFloat(i) * 58, y: r.maxY - 84, width: 38, height: 38)).fill() }
}

// The standard macOS icon shape: 824 pt rounded square centred on a 1024 canvas.
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
func icon(_ top: Int, _ bottom: Int, _ body: () -> Void) {
    shadowed(24, -10, 0.3) { color(bottom).setFill(); round(plate, 185).fill() }
    NSGraphicsContext.saveGraphicsState()
    round(plate, 185).addClip()
    fill(round(plate, 185), color(top), color(bottom))
    body()
    NSGraphicsContext.restoreGraphicsState()
}

func chevron(_ c: CGPoint, _ size: CGFloat, _ width: CGFloat) {
    color(0xFFFFFF).setStroke()
    let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
    p.move(to: CGPoint(x: c.x - size / 2, y: c.y + size)); p.line(to: CGPoint(x: c.x + size / 2, y: c.y)); p.line(to: CGPoint(x: c.x - size / 2, y: c.y - size))
    p.stroke()
}

let options: [(String, () -> Void)] = [
    // Two windows on a dark plate, in the bold colours.
    ("A", {
        icon(0x24405A, 0x0F1E2E) {
            window(CGRect(x: 160, y: 226, width: 546, height: 572), 0x3FE0BE, 0x0F9A98, dots: 0xD5FFF4, radius: 72)
            window(CGRect(x: 740, y: 226, width: 546, height: 572), 0xFFDD6B, 0xFFA928, dots: 0xFFF6D6, radius: 72)
            chevron(CGPoint(x: 436, y: 478), 118, 56)
        }
    }),
    // The windows fill the whole icon.
    ("B", {
        icon(0x14202B, 0x14202B) {
            fill(round(CGRect(x: 0, y: 0, width: 700, height: 1024), 70), color(0x35D6B4), color(0x109C9A))
            fill(round(CGRect(x: 732, y: 0, width: 600, height: 1024), 70), color(0xFFD65C), color(0xFFAE2B))
            color(0xFFFFFF, 0.8).setFill()
            for i in 0..<3 { NSBezierPath(ovalIn: CGRect(x: 208 + CGFloat(i) * 74, y: 792, width: 48, height: 48)).fill() }
            chevron(CGPoint(x: 420, y: 480), 130, 62)
        }
    }),
]

func render(_ w: Int, _ h: Int, _ body: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    body()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func paste(_ rep: NSBitmapImageRep, _ r: CGRect) {
    rep.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
}
func save(_ rep: NSBitmapImageRep, _ path: String) { try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)) }

let out = CommandLine.arguments[1]
let reps = options.map { o in render(1024, 1024, o.1) }
for (o, rep) in zip(options, reps) { save(rep, "\(out)/\(o.0).png") }
// Comparison sheet: each option large, then at Dock and list sizes, on light and dark.
save(render(1000, 760) {
    color(0xF2F2F4).setFill(); CGRect(x: 0, y: 0, width: 1000, height: 760).fill()
    color(0x1E1E22).setFill(); CGRect(x: 0, y: 0, width: 1000, height: 130).fill()
    for (i, rep) in reps.enumerated() {
        let x = CGFloat(i) * 500
        paste(rep, CGRect(x: x + 40, y: 300, width: 420, height: 420))
        (options[i].0 as NSString).draw(at: CGPoint(x: x + 238, y: 258), withAttributes: [.font: NSFont.systemFont(ofSize: 34, weight: .semibold), .foregroundColor: color(0x333338)])
        for y in [150.0, 20.0] as [CGFloat] {
            var sx = x + 110
            for s in [96.0, 64.0, 32.0] as [CGFloat] { paste(rep, CGRect(x: sx, y: y + (96 - s) / 2, width: s, height: s)); sx += s + 30 }
        }
    }
}, "\(out)/mix.png")
