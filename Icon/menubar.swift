// Compares menu bar icon styles. Usage: swift Icon/menubar.swift <output.png>
import AppKit

enum State: CaseIterable { case none, left, right }
let size = NSSize(width: 21, height: 16)

/// Big window plus a strip cut off by the right edge. Mirrored when the right window is in front.
func shapes(_ inset: CGFloat) -> (NSBezierPath, NSBezierPath) {
    let big = NSBezierPath(roundedRect: NSRect(x: 1, y: 2, width: 13, height: 12).insetBy(dx: inset, dy: inset), xRadius: 2.8 - inset, yRadius: 2.8 - inset)
    let strip = NSBezierPath(), r = 2.8 - inset, x = 15.75 + inset, right: CGFloat = 20, b = 2 + inset, t = 14 - inset
    strip.move(to: NSPoint(x: right, y: b)); strip.line(to: NSPoint(x: x + r, y: b))
    strip.appendArc(withCenter: NSPoint(x: x + r, y: b + r), radius: r, startAngle: 270, endAngle: 180, clockwise: true)
    strip.line(to: NSPoint(x: x, y: t - r))
    strip.appendArc(withCenter: NSPoint(x: x + r, y: t - r), radius: r, startAngle: 180, endAngle: 90, clockwise: true)
    strip.line(to: NSPoint(x: right, y: t))
    return (big, strip)
}
func chevron(_ width: CGFloat) -> NSBezierPath {
    let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
    p.move(to: NSPoint(x: 6.2, y: 10.8)); p.line(to: NSPoint(x: 9, y: 8)); p.line(to: NSPoint(x: 6.2, y: 5.2)); return p
}
func outline() { let (b, s) = shapes(0.7); for p in [b, s] { p.lineWidth = 1.4; p.stroke() } }
func cut(_ body: () -> Void) { NSGraphicsContext.current!.compositingOperation = .destinationOut; body(); NSGraphicsContext.current!.compositingOperation = .sourceOver }

let styles: [(String, (State) -> Void)] = [
    ("1 Solid", { s in if s == .none { outline() } else { let (b, p) = shapes(0); b.fill(); p.fill() } }),
    ("2 Arrow", { s in
        if s == .none { outline(); return }
        let (b, p) = shapes(0); b.fill(); p.fill(); cut { chevron(1.9).stroke() }
    }),
    ("3 Front filled", { s in
        outline(); if s != .none { shapes(0).0.fill() }
    }),
]
func icon(_ draw: @escaping (State) -> Void, _ s: State, _ color: NSColor) -> NSImage {
    NSImage(size: size, flipped: false) { _ in
        if s == .right { let t = NSAffineTransform(); t.translateX(by: size.width, yBy: 0); t.scaleX(by: -1, yBy: 1); t.concat() }
        color.set(); draw(s); return true
    }
}
// Rasterised at 2x like the real menu bar, then magnified, so blur shows up here too.
func raster(_ i: NSImage) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 42, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    i.draw(in: NSRect(x: 0, y: 0, width: 42, height: 32)); NSGraphicsContext.restoreGraphicsState(); return r
}
let W = 1200, H = 560
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
NSColor(white: 0.96, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ pt: CGFloat = 20) { (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: pt, weight: .medium), .foregroundColor: NSColor(white: 0.2, alpha: 1)]) }
for (i, t) in ["No pair", "Left in front", "Right in front", "Actual size"].enumerated() { text(t, 210 + CGFloat(i) * 215 + (i == 3 ? 40 : 20), 515) }
for (row, style) in styles.enumerated() {
    let y = CGFloat(355 - row * 170)
    text(style.0, 24, y + 58)
    for (c, s) in State.allCases.enumerated() {
        let x = 210 + CGFloat(c) * 215
        for (dark, dy) in [(false, 76.0), (true, 0.0)] as [(Bool, CGFloat)] {
            NSColor(white: dark ? 0.13 : 1, alpha: 1).setFill(); NSRect(x: x, y: y + dy, width: 190, height: 72).fill()
            let r = raster(icon(style.1, s, dark ? .white : .black))
            NSGraphicsContext.current!.imageInterpolation = .none
            r.draw(in: NSRect(x: x + 53, y: y + dy + 4, width: 84, height: 64), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.none.rawValue])
            let ax = 870 + CGFloat(c) * 80
            NSColor(white: dark ? 0.13 : 1, alpha: 1).setFill(); NSRect(x: ax, y: y + dy, width: 80, height: 72).fill()
            r.draw(in: NSRect(x: ax + 19, y: y + dy + 20, width: 42, height: 32), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
    }
}
NSGraphicsContext.current!.flushGraphics()
try! sheet.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
